import CryptoKit
import Foundation
import Security

nonisolated enum MusicServiceKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case smb, webDAV, navidrome, fnMusic, fnDrive
    var id: Self { self }
    var isFileServer: Bool { self == .smb || self == .webDAV || self == .fnDrive }
    var addressPrefix: String { self == .smb ? "smb://" : "https://" }

    func normalizedAddress(_ value: String) -> String {
        // A pasted URL may follow the editable prefix already in the field.
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = value.range(of: "://") else { return value }
        let rest = String(value[first.upperBound...])
        let schemes = self == .smb ? ["smb://"] : ["http://", "https://"]
        return schemes.contains(where: { rest.lowercased().hasPrefix($0) }) ? rest : value
    }

    var title: String {
        switch self {
        case .smb: "SMB"
        case .webDAV: "WebDAV"
        case .navidrome: "Navidrome"
        case .fnMusic: L10n.string("ui.service.fn_music")
        case .fnDrive: L10n.string("ui.service.fn_drive")
        }
    }
    var icon: String {
        switch self {
        case .smb: "externaldrive.connected.to.line.below"
        case .webDAV: "globe"
        case .navidrome: "music.note.house"
        case .fnMusic: "music.note.list"
        case .fnDrive: "icloud"
        }
    }
}

nonisolated struct MusicService: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let kind: MusicServiceKind
    let name: String
    let url: URL
    let username: String
    let domain: String
    var folder: [String]

    static func make(id: UUID, kind: MusicServiceKind, name: String, address: String, port: String,
                     https: Bool, username: String, domain: String) throws -> Self {
        let address = kind.normalizedAddress(address)
        let scheme = kind == .smb ? "smb" : (https ? "https" : "http")
        let input = address.contains("://") ? address : "\(scheme)://\(address)"
        guard var parts = URLComponents(string: input),
              let host = parts.host, !host.isEmpty,
              let suppliedScheme = parts.scheme?.lowercased(),
              (kind == .smb ? ["smb"] : ["https", "http"]).contains(suppliedScheme),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              !parts.percentEncodedPath.lowercased().contains("%2f") else { throw ServiceError.address }
        if kind == .smb || kind == .fnMusic || kind == .fnDrive { parts.scheme = scheme }
        if !port.isEmpty {
            guard let number = Int(port), (1...65535).contains(number) else { throw ServiceError.address }
            if parts.port == nil { parts.port = number }
        }
        if let port = parts.port, !(1...65535).contains(port) { throw ServiceError.address }
        let path = parts.path.split(separator: "/").map(String.init)
        guard path.allSatisfy(validName) else { throw ServiceError.address }
        var base = kind == .smb ? [] : path
        if kind == .fnMusic, base.last == "music" { base.removeLast() }
        if kind == .navidrome, base.last == "rest" { base.removeLast() }
        parts.path = "/" + (base.isEmpty ? "" : base.joined(separator: "/") + "/")
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = parts.url, !user.isEmpty || kind == .smb || kind == .webDAV else { throw ServiceError.address }
        return Self(id: id, kind: kind, name: name.isEmpty ? "\(kind.title) · \(host)" : name,
                    url: url, username: user, domain: domain, folder: kind == .smb ? path : [])
    }

    static func validName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\") && !name.contains("\0")
    }

    var identity: String { [id.uuidString, kind.rawValue, url.absoluteString, domain, username].joined(separator: "\u{1f}") }
}

nonisolated enum ServiceError: LocalizedError {
    case smbConnection, address, authentication, reenter, response, keychain, folder, tooLarge, incomplete, disconnected
    case http(Int), unsafeWrite, recovery(String)
    var errorDescription: String? {
        switch self {
        case .smbConnection: L10n.string("ui.service.smb_connection")
        case .address: L10n.string("ui.service.invalid_address")
        case .authentication: L10n.string("ui.service.invalid_login")
        case .reenter: L10n.string("ui.service.reenter")
        case .response: L10n.string("ui.service.invalid_response")
        case .keychain: L10n.string("ui.service.keychain")
        case .folder: L10n.string("ui.service.select_folder")
        case .tooLarge: L10n.string("ui.service.large")
        case .incomplete: L10n.string("ui.service.incomplete")
        case .disconnected: L10n.string("ui.service.disconnected")
        case .unsafeWrite: L10n.string("ui.service.unsafe_write")
        case .recovery(let name): L10n.format("ui.service.recovery", name)
        case .http(let code): L10n.format("ui.service.http", code)
        }
    }
}

nonisolated enum MusicCredentials {
    private static func query(_ id: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "top.lordly.yubing.music-services",
         kSecAttrAccount as String: id.uuidString]
    }

    static func password(_ id: UUID) throws -> String {
        var request = query(id)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let password = String(data: data, encoding: .utf8) else { throw ServiceError.keychain }
        return password
    }

    static func save(_ password: String, for id: UUID) throws {
        let attributes: [String: Any] = [kSecValueData as String: Data(password.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let original = query(id)
        var status = SecItemUpdate(original as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(original.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ServiceError.keychain }
    }

    static func delete(_ id: UUID) throws {
        let status = SecItemDelete(query(id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ServiceError.keychain }
    }
}

nonisolated struct ServiceTrack: Codable, Identifiable, Sendable {
    let id: Int
    let serviceID: UUID
    let key: String
    let ext: String
    var revision: String
    var fileRevision: String?
    var discNumber: Int?
    // Persist user edits outside the disposable playback cache. Server writes
    // expire on an external file change. Library-only edits survive rescans.
    var edited: Bool?
    var writtenToFile: Bool?
    var editedCover: String?
    var title: String
    var artist: String?
    var album: String?
    var albumArtist: String?
    var trackNumber: Int?
    var durationMS: Int
    var info: LocalAudioInfo?
    var cover: String?
    var sidecar: String?
    var artFile: String?
    let directoryGroup: String?

    mutating func apply(_ metadata: LocalMusicTrack, fileServer: Bool) {
        info = metadata.audioInfo ?? info
        if metadata.durationMS > 0 { durationMS = metadata.durationMS }
        artFile = metadata.artworkName
        if fileServer && edited != true {
            title = metadata.title
            artist = metadata.artist ?? artist
            album = metadata.album ?? album
            albumArtist = metadata.albumArtist
            trackNumber = metadata.trackNumber
            discNumber = metadata.discNumber
        }
    }

    mutating func setTags(_ value: LocalMusicTrack, coverName: String?, written: Bool) {
        title = value.title
        artist = value.artist
        album = value.album
        trackNumber = value.trackNumber
        discNumber = value.discNumber
        editedCover = coverName
        edited = true
        writtenToFile = written
    }

    var editableMetadata: LocalMusicTrack {
        LocalMusicTrack(id: id, title: title, artist: artist, album: album, durationMS: durationMS,
                        fileExtension: ext, albumArtist: albumArtist, trackNumber: trackNumber, discNumber: discNumber)
    }

    // The local importer allocates IDs in [Int.min/2, Int.min/4). Network
    // IDs stay below that range. Paths and service accounts never go into Song.
    static func isRemote(_ id: Int) -> Bool { id < Int.min / 2 }
    private static func identifier(_ text: String) -> Int {
        let digest = SHA256.hash(data: Data(text.utf8))
        let number = digest.prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        return Int.min + Int(number & UInt64(Int.max / 2))
    }

    init(service: MusicService, key: String, ext: String, revision: String, title: String,
         artist: String?, album: String?, albumArtist: String? = nil, trackNumber: Int? = nil,
         durationMS: Int = 0, cover: String? = nil, sidecar: String? = nil) {
        id = Self.identifier("\(service.identity)\u{1f}song\u{1f}\(key)")
        serviceID = service.id
        directoryGroup = service.kind.isFileServer && album != nil ? (key as NSString).deletingLastPathComponent : nil
        self.key = key
        self.ext = ext
        self.revision = revision
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.trackNumber = trackNumber
        self.durationMS = durationMS
        self.cover = cover
        self.sidecar = sidecar
    }

    var cacheDirectory: URL {
        let version = Self.identifier("\(revision)\u{1f}\(ext)")
        return ServiceFiles.cache(serviceID).appending(path: "\(id)-\(version)", directoryHint: .isDirectory)
    }

    var artworkURL: URL? {
        if let editedCover { return ServiceFiles.edits(serviceID).appending(component: editedCover) }
        if let cover, !cover.isEmpty {
            let key = Self.identifier("\(serviceID):\(cover)")
            return ServiceFiles.cache(serviceID).appending(path: "Art/\(key).jpg")
        }
        return artFile.map { cacheDirectory.appending(component: $0) }
    }

    var song: Song {
        let art = artworkURL?.absoluteString
        let scope = serviceID.uuidString
        func performer(_ name: String) -> Artist {
            Artist(id: Self.identifier("\(scope):artist:\(name.lowercased())"), name: name, picURL: art)
        }
        let artists = artist.map { [performer($0)] } ?? []
        let group = directoryGroup.map { "folder:\($0)" } ?? "tags:\(album ?? "")\u{1f}\(albumArtist ?? artist ?? "")"
        let albumID = Self.identifier("\(scope):album:\(group)")
        let release = Album(id: album == nil ? id : albumID, name: album ?? "", picURL: art,
                            artists: albumArtist.map { [performer($0)] } ?? artists)
        return Song(id: id, name: title, artists: artists, album: release, durationMS: durationMS, trackNumber: trackNumber, disc: discNumber.map(String.init))
    }
}

nonisolated enum ServiceFiles {
    static let root = URL.applicationSupportDirectory.appending(path: "MusicServices", directoryHint: .isDirectory)
    static let cacheRoot = URL.cachesDirectory.appending(path: "MusicServices", directoryHint: .isDirectory)
    static func edits(_ id: UUID) -> URL { root.appending(path: id.uuidString, directoryHint: .isDirectory) }
    static func catalog(_ id: UUID) -> URL { root.appending(path: "\(id.uuidString).json") }
    static func cache(_ id: UUID) -> URL { cacheRoot.appending(path: id.uuidString, directoryHint: .isDirectory) }
}
