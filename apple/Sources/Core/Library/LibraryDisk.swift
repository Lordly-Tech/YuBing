import Foundation

actor LibraryDisk {
    struct Catalog: Sendable {
        let tracks: [LocalTrack]
        let skipped: Int
        let complete: Bool
    }

    struct ImportReport: Sendable {
        var added = 0
        var existing = 0
        var failed: [String] = []
    }

    private struct CachedTrack: Codable {
        let signature: String
        let track: LocalTrack
    }

    nonisolated let paths: LibraryPaths
    private let files = FileManager.default

    init(paths: LibraryPaths) { self.paths = paths }

    func index() async throws -> Catalog {
        try prepareDirectories()
        let prior = (try? JSONDecoder().decode([String: CachedTrack].self, from: Data(contentsOf: paths.metadata))) ?? [:]
        var refreshed: [String: CachedTrack] = [:]
        var covers: [String: [String: URL]] = [:]
        var skipped = 0
        var complete = true
        guard let enumerator = files.enumerator(at: paths.library, includingPropertiesForKeys: Array(LocalMusicFiles.fileKeys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in complete = false; return true }
        ) else { throw LocalFileError.invalidPath }
        while let url = enumerator.nextObject() as? URL {
            try Task.checkCancellation()
            guard LocalMusicFiles.audioExtensions.contains(url.pathExtension.lowercased()) else { continue }
            guard let values = try? url.resourceValues(forKeys: LocalMusicFiles.fileKeys),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  let path = LocalMusicFiles.relativePath(url, in: paths.library) else { skipped += 1; continue }
            let parent = url.deletingLastPathComponent()
            if covers[parent.path] == nil { covers[parent.path] = LocalMusicFiles.siblingFiles(in: parent) }
            let cover = LocalMusicFiles.cover(for: url, among: covers[parent.path] ?? [:])
            let footprint = LocalMusicFiles.signature(url) + "|" + (cover.map(LocalMusicFiles.signature) ?? "")
            if let previous = prior[path], previous.signature == footprint,
               previous.track.artworkKey.map({ files.fileExists(atPath: paths.artworkURL($0).path) }) ?? true {
                refreshed[path] = previous
            } else {
                var (track, artwork) = await TrackMetadataReader.read(url: url, id: path, cover: cover)
                if let artwork {
                    let key = LocalMusicFiles.stableKey(path + "\n" + footprint)
                    let output = paths.artworkURL(key)
                    if (try? artwork.write(to: output, options: .atomic)) != nil { track.artworkKey = key }
                }
                refreshed[path] = CachedTrack(signature: footprint, track: track)
            }
        }
        try Task.checkCancellation()
        if complete {
            try? JSONEncoder().encode(refreshed).write(to: paths.metadata, options: .atomic)
            let live = Set(refreshed.values.compactMap(\.track.artworkKey))
            for entry in (try? files.contentsOfDirectory(at: paths.artwork, includingPropertiesForKeys: nil)) ?? []
                where entry.pathExtension == "jpg" && !live.contains(entry.deletingPathExtension().lastPathComponent) {
                try? files.removeItem(at: entry)
            }
        }
        return Catalog(tracks: refreshed.values.map(\.track).sorted(by: LocalTrack.inTitleOrder), skipped: skipped, complete: complete)
    }

    func importSelections(_ urls: [URL]) throws -> ImportReport {
        try prepareDirectories()
        let imports = paths.library.appendingPathComponent("Imports", isDirectory: true)
        let library = LocalMusicFiles.resolved(paths.library)
        try files.createDirectory(at: imports, withIntermediateDirectories: true)
        guard LocalMusicFiles.relativePath(imports, in: library) != nil else { throw LocalFileError.invalidPath }
        var report = ImportReport()
        var standalone: [String: [URL]] = [:]
        for url in urls {
            try Task.checkCancellation()
            let selected = LocalMusicFiles.resolved(url)
            let values = try? selected.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            let directory = values?.isDirectory == true || url.hasDirectoryPath
            if selected.pathComponents == library.pathComponents || LocalMusicFiles.relativePath(selected, in: library) != nil {
                if directory {
                    report.existing += try countManagedSongs(in: selected)
                } else if values?.isRegularFile == true, LocalMusicFiles.audioExtensions.contains(url.pathExtension.lowercased()) {
                    report.existing += 1
                }
                continue
            }
            if directory {
                do {
                    let count = try coordinated(url) { try copyFolder($0, into: imports) }
                    report.added += count.added; report.existing += count.existing
                } catch is CancellationError { throw CancellationError() }
                catch { report.failed.append("\(url.lastPathComponent) — \(error.localizedDescription)") }
            } else {
                standalone[url.deletingLastPathComponent().standardizedFileURL.path, default: []].append(url)
            }
        }
        for group in standalone.values {
            let music = group.filter { LocalMusicFiles.audioExtensions.contains($0.pathExtension.lowercased()) }
            guard !music.isEmpty else { report.failed.append(contentsOf: group.map(\.lastPathComponent)); continue }
            let ordinaryFiles = group.filter { Self.importable($0) }
            let subfolder = imports.appendingPathComponent(music.first?.deletingLastPathComponent().lastPathComponent ?? "Files", isDirectory: true)
            guard LocalMusicFiles.relativePath(subfolder, in: library) != nil else { throw LocalFileError.invalidPath }
            try files.createDirectory(at: subfolder, withIntermediateDirectories: true)
            var associatedNames: [String: String] = [:]
            for url in music {
                do {
                    let result = try coordinated(url) { try copyFile($0, named: url.lastPathComponent, into: subfolder) }
                    if result.added { report.added += 1 } else { report.existing += 1 }
                    let originalStem = url.deletingPathExtension().lastPathComponent.lowercased()
                    if associatedNames[originalStem] == nil {
                        associatedNames[originalStem] = result.url.deletingPathExtension().lastPathComponent
                    }
                } catch is CancellationError { throw CancellationError() }
                catch { report.failed.append("\(url.lastPathComponent) — \(error.localizedDescription)") }
            }
            for url in ordinaryFiles where !LocalMusicFiles.audioExtensions.contains(url.pathExtension.lowercased()) {
                let stem = url.deletingPathExtension().lastPathComponent
                let key = stem.lowercased()
                let parts = key.split(separator: ".")
                let inherited = parts.count > 1 ? associatedNames[parts.dropLast().joined(separator: ".")] : nil
                let adjustedStem = associatedNames[key] ?? inherited.map { $0 + "." + parts.last! } ?? stem
                let recognized = associatedNames[key] != nil || inherited != nil ||
                    (["cover", "front", "folder"].contains(key) && LocalMusicFiles.imageExtensions.contains(url.pathExtension.lowercased()))
                guard recognized else { report.failed.append(url.lastPathComponent); continue }
                do {
                    _ = try coordinated(url) { try copyFile($0, named: adjustedStem + "." + url.pathExtension, into: subfolder) }
                } catch is CancellationError { throw CancellationError() }
                catch { report.failed.append("\(url.lastPathComponent) — \(error.localizedDescription)") }
            }
            report.failed.append(contentsOf: group.filter { !Self.importable($0) }.map(\.lastPathComponent))
        }
        return report
    }

    func lyrics(for track: LocalTrack) -> LocalLyrics {
        guard let song = try? paths.trackURL(track.id) else { return LocalLyrics() }
        let overrides = LocalMusicFiles.siblingFiles(in: paths.attachedLyrics)
        let hash = LocalMusicFiles.stableKey(track.id)
        for ext in ["yrc", "ttml", "lrc", "txt"] {
            if let file = overrides[hash + "." + ext], let text = try? LocalLyrics.readText(file) {
                let parsed = LocalLyrics.parse(text, format: ext)
                if !parsed.isEmpty { return parsed }
            }
        }
        let siblings = LocalMusicFiles.siblingFiles(in: song.deletingLastPathComponent())
        let stem = song.deletingPathExtension().lastPathComponent.lowercased()
        func siblingText(_ names: [String]) -> String? {
            for name in names {
                if let file = siblings[stem + name], let text = try? LocalLyrics.readText(file) { return text }
            }
            return nil
        }
        let translation = siblingText([".translation.lrc", ".trans.lrc", ".tr.lrc"]) ?? ""
        let romanization = siblingText([".romanization.lrc", ".roma.lrc"]) ?? ""
        var untimed: LocalLyrics?
        for ext in ["yrc", "ttml", "lrc", "txt"] {
            if let text = siblingText(["." + ext]) {
                let parsed = LocalLyrics.parse(text, format: ext, translation: translation, romanization: romanization)
                if !parsed.timed.isEmpty { return parsed }
                if !parsed.plain.isEmpty, untimed == nil { untimed = parsed }
            }
        }
        if let text = track.embeddedLyrics {
            let parsed = LocalLyrics.parse(text, translation: translation, romanization: romanization)
            if !parsed.timed.isEmpty { return parsed }
            if let untimed { return untimed }
            return parsed
        }
        return untimed ?? LocalLyrics()
    }

    func attachLyrics(_ url: URL, to track: LocalTrack) throws -> LocalLyrics {
        try prepareDirectories()
        let ext = url.pathExtension.lowercased()
        guard LocalLyrics.formats.contains(ext) else { throw LocalFileError.lyricsUnreadable }
        let text = try coordinated(url) { try LocalLyrics.readText($0) }
        let parsed = LocalLyrics.parse(text, format: ext)
        guard !parsed.isEmpty else { throw LocalFileError.lyricsEmpty }
        let hash = LocalMusicFiles.stableKey(track.id)
        let dest = paths.attachedLyrics.appendingPathComponent(hash).appendingPathExtension(ext)
        try Data(text.utf8).write(to: dest, options: .atomic)
        for existing in LocalMusicFiles.siblingFiles(in: paths.attachedLyrics).values
            where existing.deletingPathExtension().lastPathComponent == hash && existing != dest {
            try? files.removeItem(at: existing)
        }
        return parsed
    }

    private func prepareDirectories() throws {
        for url in [paths.library, paths.support, paths.artwork, paths.attachedLyrics] {
            try files.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    private static func importable(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return LocalMusicFiles.audioExtensions.contains(ext) || LocalLyrics.formats.contains(ext) || LocalMusicFiles.imageExtensions.contains(ext)
    }

    private func countManagedSongs(in directory: URL) throws -> Int {
        let keys = LocalMusicFiles.fileKeys
        guard let enumerator = files.enumerator(at: directory, includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { throw LocalFileError.invalidPath }
        var count = 0
        for case let file as URL in enumerator {
            try Task.checkCancellation()
            guard LocalMusicFiles.audioExtensions.contains(file.pathExtension.lowercased()),
                  let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true, values.isSymbolicLink != true,
                  LocalMusicFiles.relativePath(file, in: paths.library) != nil else { continue }
            count += 1
        }
        return count
    }

    private func copyFolder(_ source: URL, into imports: URL) throws -> (added: Int, existing: Int) {
        guard LocalMusicFiles.resolved(paths.library).pathComponents != LocalMusicFiles.resolved(source).pathComponents,
              LocalMusicFiles.relativePath(paths.library, in: source) == nil,
              let enumerator = files.enumerator(at: source, includingPropertiesForKeys: Array(LocalMusicFiles.fileKeys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { throw LocalFileError.invalidPath }
        var byDirectory: [String: [(String, URL)]] = [:]
        while let url = enumerator.nextObject() as? URL {
            try Task.checkCancellation()
            guard Self.importable(url),
                  let values = try? url.resourceValues(forKeys: LocalMusicFiles.fileKeys),
                  values.isRegularFile == true, values.isSymbolicLink != true,
                  let path = LocalMusicFiles.relativePath(url, in: source) else { continue }
            byDirectory[(path as NSString).deletingLastPathComponent, default: []].append((path, url))
        }
        let musicDirectories = byDirectory.values.filter { group in
            group.contains { LocalMusicFiles.audioExtensions.contains($0.1.pathExtension.lowercased()) }
        }
        guard !musicDirectories.isEmpty else { throw LocalFileError.noSupportedMusic }
        let target = imports.appendingPathComponent(source.lastPathComponent, isDirectory: true)
        // Use a new collection when a folder with the same name already exists and differs. This keeps
        // sidecar artwork and lyrics with their original song even when track names collide.
        var destination = target
        for suffix in 1...9_999 {
            if !files.fileExists(atPath: destination.path) { break }
            let songs = musicDirectories.flatMap { $0 }.filter { LocalMusicFiles.audioExtensions.contains($0.1.pathExtension.lowercased()) }
            let matching = musicDirectories.flatMap { $0 }.allSatisfy { path, url in
                guard let previous = try? LocalMusicFiles.safeURL(path, in: destination) else { return false }
                return files.contentsEqual(atPath: url.path, andPath: previous.path)
            }
            if matching { return (0, songs.count) }
            guard suffix < 9_999 else { throw LocalFileError.invalidPath }
            destination = imports.appendingPathComponent(source.lastPathComponent + " (\(suffix + 1))", isDirectory: true)
        }
        let staging = imports.appendingPathComponent(".import-" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: staging) }
        var added = 0
        for (path, url) in musicDirectories.flatMap({ $0 }) {
            try Task.checkCancellation()
            let dest = try LocalMusicFiles.safeURL(path, in: staging)
            try files.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.copyItem(at: url, to: dest)
            if LocalMusicFiles.audioExtensions.contains(url.pathExtension.lowercased()) { added += 1 }
        }
        try files.moveItem(at: staging, to: destination)
        return (added, 0)
    }

    private func copyFile(_ source: URL, named name: String, into parent: URL) throws -> (url: URL, added: Bool) {
        let values = try source.resourceValues(forKeys: LocalMusicFiles.fileKeys)
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw LocalFileError.missingFile }
        let stem = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        for suffix in 1...9_999 {
            try Task.checkCancellation()
            let newName = suffix == 1 ? name : "\(stem) (\(suffix)).\(ext)"
            let destination = try LocalMusicFiles.safeURL(newName, in: parent)
            if files.fileExists(atPath: destination.path) {
                if files.contentsEqual(atPath: source.path, andPath: destination.path) { return (destination, false) }
                continue
            }
            let temporary = parent.appendingPathComponent(".import-" + UUID().uuidString)
            defer { try? files.removeItem(at: temporary) }
            try files.copyItem(at: source, to: temporary)
            try files.moveItem(at: temporary, to: destination)
            return (destination, true)
        }
        throw LocalFileError.invalidPath
    }

    private func coordinated<T>(_ url: URL, work: (URL) throws -> T) throws -> T {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var result: Result<T, Error>?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { resolved in
            result = Result { try work(resolved) }
        }
        if let result { return try result.get() }
        throw coordinationError ?? LocalFileError.missingFile as NSError
    }
}
