import Foundation
import AMSMB2

nonisolated struct ShareEntry: Sendable {
    let name: String
    let directory: Bool
    var revision: String = ""
    var entityTag: String?
}

// A scan uses one authenticated SMB tree at a time. A new file transfer
// gets a separate connection so browsing cannot switch the active tree.
final class MusicShare {
    let service: MusicService
    private var smb: SMB2Manager?
    private let makeSMB: (() throws -> SMB2Manager)?
    private var share: String?
    private let http: ServiceHTTP?

    init(_ service: MusicService, password: String) throws {
        self.service = service
        if service.kind == .smb {
            let credentials = service.username.isEmpty ? nil : URLCredential(user: service.username, password: password, persistence: .none)
            let factory = { () throws -> SMB2Manager in
                guard let manager = SMB2Manager(url: service.url, domain: service.domain, credential: credentials) else {
                    throw ServiceError.address
                }
                manager.timeout = 30
                return manager
            }
            makeSMB = factory
            smb = try factory()
            http = nil
        } else {
            makeSMB = nil
            smb = nil
            http = ServiceHTTP(service, password: password)
        }
    }

    private func connect(_ manager: SMB2Manager, path: [String]) async throws -> String {
        guard let root = path.first, path.allSatisfy(MusicService.validName) else { throw ServiceError.folder }
        if root != share {
            try await manager.connectShare(name: root)
            share = root
        }
        return "/" + path.dropFirst().joined(separator: "/")
    }

    private func url(for path: [String], directory: Bool) throws -> URL {
        guard path.allSatisfy(MusicService.validName) else { throw ServiceError.address }
        return path.enumerated().reduce(service.url) { url, part in
            url.appending(component: part.element, directoryHint: directory || part.offset < path.count - 1 ? .isDirectory : .notDirectory)
        }
    }

    func entries(_ path: [String]) async throws -> [ShareEntry] {
        try Task.checkCancellation()
        #if DEBUG
        if let simulated = SimulatorMusicFixture.simulatedService, service.url.host == simulated.url.host {
            return (1...9).map { ShareEntry(name: "Track \($0).flac", directory: false) }
        }
        #endif
        if let makeSMB {
            // Local network authorization may still be settling on first use.
            // Retry only initial directory reads, never writes or a bad login.
            guard share == nil else { return try await smbEntries(path) }
            return try await Self.firstSMBRead { retry in
                if retry {
                    self.smb = try makeSMB()
                    self.share = nil
                }
                return try await self.smbEntries(path)
            }
        }
        guard let http else { throw ServiceError.address }
        let folder = try url(for: path, directory: true)
        var request = URLRequest(url: folder)
        request.httpMethod = "PROPFIND"
        request.setValue("1", forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getetag/><d:getlastmodified/><d:getcontentlength/></d:prop></d:propfind>
        """.utf8)
        let data = try await http.data(request)
        return try WebDAVListing(folder: folder).parse(data)
    }

    static func firstSMBRead<T>(_ read: (_ retry: Bool) async throws -> T) async throws -> T {
        for attempt in 0...2 {
            try Task.checkCancellation()
            do { return try await read(attempt > 0) }
            catch let error as POSIXError where [.EPERM, .ENETUNREACH, .EHOSTUNREACH, .ENETDOWN].contains(error.code) {
                try Task.checkCancellation()
                guard attempt < 2 else { throw ServiceError.smbConnection }
                try await Task.sleep(for: .milliseconds(attempt == 0 ? 400 : 1200))
            }
        }
        throw ServiceError.smbConnection
    }

    private func smbEntries(_ path: [String]) async throws -> [ShareEntry] {
        guard let smb else { throw ServiceError.disconnected }
        if path.isEmpty {
            let shares = try await smb.listShares()
            return shares.compactMap { MusicService.validName($0.name) ? ShareEntry(name: $0.name, directory: true) : nil }
        }
        let relative = try await connect(smb, path: path)
        let rows = try await smb.contentsOfDirectory(atPath: relative)
        return rows.compactMap { row in
            guard let name = row[.nameKey] as? String, MusicService.validName(name),
                  row[.isSymbolicLinkKey] as? Bool != true else { return nil }
            let size = (row[.fileSizeKey] as? NSNumber)?.int64Value ?? 0
            let date = (row[.contentModificationDateKey] as? Date)?.timeIntervalSince1970 ?? 0
            return ShareEntry(name: name, directory: row[.isDirectoryKey] as? Bool == true, revision: "\(size):\(date)")
        }
    }

    func download(_ key: String, to destination: URL) async throws {
        let path = key.split(separator: "/").map(String.init)
        guard path.starts(with: service.folder), path.count > service.folder.count else { throw ServiceError.folder }
        if let smb {
            let relative = try await connect(smb, path: path)
            try await smb.downloadItem(atPath: relative, to: destination, progress: nil)
        } else if let http {
            try await http.download(URLRequest(url: url(for: path, directory: false)), to: destination)
        }
    }

    // Always compare the exact file revision, separately from sidecar and cover changes.
    func replace(_ track: ServiceTrack, with file: URL) async throws -> String {
        let path = track.key.split(separator: "/").map(String.init)
        guard track.serviceID == service.id, path.starts(with: service.folder), path.count > service.folder.count,
              let name = path.last, let expected = track.fileRevision, !expected.isEmpty else { throw TagWriteError.changed }
        let parent = Array(path.dropLast())
        func current() async throws -> ShareEntry {
            guard let item = try await entries(parent).first(where: { !$0.directory && $0.name == name }) else {
                throw TagWriteError.changed
            }
            return item
        }
        let before = try await current()
        guard before.revision == expected else { throw TagWriteError.changed }
        try Task.checkCancellation()
        if let http {
            guard let tag = before.entityTag, tag.hasPrefix("\"") else {
                throw ServiceError.unsafeWrite
            }
            try await http.replace(url(for: path, directory: false), with: file, entityTag: tag)
        } else if let smb {
            let version = expected.split(separator: ":")
            guard version.count == 2, (Int64(version[0]) ?? 0) > 0, (Double(version[1]) ?? 0) > 0 else {
                throw ServiceError.unsafeWrite
            }
            let original = try await connect(smb, path: path)
            let prefix = ".yubing-\(UUID().uuidString)"
            let staged = try await connect(smb, path: parent + [prefix + ".tmp"])
            let backup = try await connect(smb, path: parent + [prefix + ".bak"])
            do {
                try await smb.uploadItem(at: file, toPath: staged, progress: nil)
                let attributes = try await smb.attributesOfItem(atPath: staged)
                let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize
                guard let size, size > 0, (attributes[.fileSizeKey] as? NSNumber)?.intValue == size else {
                    throw TagWriteError.failed
                }
                guard try await current().revision == expected else { throw TagWriteError.changed }
                try Task.checkCancellation()
                // SMB rename is non-overwriting. Keep the original until the new name is in place.
                try await smb.moveItem(atPath: original, toPath: backup)
                do { try await smb.moveItem(atPath: staged, toPath: original) }
                catch {
                    do { try await smb.moveItem(atPath: backup, toPath: original) }
                    catch { throw ServiceError.recovery(prefix + ".bak") }
                    throw error
                }
                try? await smb.removeItem(atPath: backup)
            } catch {
                try? await smb.removeItem(atPath: staged)
                throw error
            }
        } else { throw ServiceError.disconnected }
        return try await current().revision
    }

    func catalog(limit: ServiceImportLimit? = nil) async throws -> [ServiceTrack] {
        if service.kind == .smb && service.folder.isEmpty { throw ServiceError.folder }
        var pending = [service.folder]
        var visited = Set<[String]>()
        var seen = Set<Int>()
        var tracks: [ServiceTrack] = []
        while let path = pending.popLast() {
            guard visited.insert(path).inserted else { continue }
            guard visited.count <= 20_000, tracks.count <= 200_000, path.count <= 64 else { throw ServiceError.tooLarge }
            let items = try await entries(path).filter { !$0.name.hasPrefix(".") }
            let files = Dictionary(items.filter { !$0.directory }.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
            for item in items {
                let location = path + [item.name]
                if item.directory { pending.append(location); continue }
                let file = item.name as NSString
                let ext = file.pathExtension.lowercased()
                guard LocalMusicLibrary.audioExtensions.contains(ext) else { continue }
                let stem = file.deletingPathExtension
                let names = stem.components(separatedBy: " - ")
                let title = names.count > 1 ? names.dropFirst().joined(separator: " - ") : stem
                let artist = names.count > 1 ? names.first : (path.count > service.folder.count + 1 ? path.dropLast().last : nil)
                let sidecar = ["ttml", "yrc", "lrc", "txt"].compactMap { files[stem.lowercased() + "." + $0] }.first
                let cover = ["cover.jpg", "folder.jpg", "cover.png", "folder.png"].compactMap { files[$0] }.first
                var track = ServiceTrack(service: service, key: location.joined(separator: "/"), ext: ext,
                    revision: [item.revision, sidecar?.revision ?? "", cover?.revision ?? ""].joined(separator: ":"),
                    title: title, artist: artist, album: path.count > service.folder.count ? path.last : nil,
                    cover: cover.map { (path + [$0.name]).joined(separator: "/") },
                    sidecar: sidecar.map { (path + [$0.name]).joined(separator: "/") })
                guard seen.insert(track.id).inserted else { continue }
                track.fileRevision = item.revision
                try limit?.check(tracks.count + 1)
                tracks.append(track)
            }
        }
        return tracks.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

private final class WebDAVListing: NSObject, XMLParserDelegate {
    let folder: URL
    private var items: [ShareEntry] = []
    private var text = "", href = "", revision = ""
    private var entityTag: String?
    private var directory = false, multistatus = false, sawResponse = false
    init(folder: URL) { self.folder = folder }

    func parse(_ data: Data) throws -> [ShareEntry] {
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = self
        guard parser.parse(), multistatus, sawResponse else { throw ServiceError.response }
        return items
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        text = ""
        switch name {
        case "multistatus": multistatus = true
        case "response": href = ""; revision = ""; directory = false; entityTag = nil
        case "collection": directory = true
        default: break
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "href": href = value
        case "getetag":
            if !value.isEmpty { entityTag = value }
            revision += ":" + value
        case "getcontentlength", "getlastmodified": revision += ":" + value
        case "response":
            guard !href.isEmpty, let child = URL(string: href, relativeTo: folder)?.absoluteURL,
                  !child.path(percentEncoded: true).lowercased().contains("%2f") else { return }
            // Only accept immediate children, then rebuild URLs from the configured origin.
            let components = child.path(percentEncoded: false).split(separator: "/")
            let base = folder.path(percentEncoded: false).split(separator: "/")
            guard components.starts(with: base) else { return }
            sawResponse = true
            guard components.count == base.count + 1, let last = components.last,
                  MusicService.validName(String(last)) else { return }
            items.append(ShareEntry(name: String(last), directory: directory || child.hasDirectoryPath, revision: revision, entityTag: entityTag))
        default: break
        }
    }
}
