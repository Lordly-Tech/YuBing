import Foundation

// Keep this independent of the active music source and the watch's own play history.
nonisolated struct WatchRecentTrack: Codable, Equatable, Identifiable, Sendable {
    static let contextKey = "phoneRecentTracks"
    static let dateKey = "phoneRecentDate"
    static let limit = 30
    let id: Int64
    let title: String
    let artist: String
    var artwork: Data?

    static func encodePreview(_ tracks: [Self]) throws -> Data {
        // Reserve room for the WatchConnectivity dictionary and unusually long tags.
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        var preview = Array(tracks.prefix(limit))
        let budget = 56 * 1024
        var data = try encoder.encode(preview)
        if data.count > budget {
            preview = preview.map {
                Self(id: $0.id, title: String($0.title.unicodeScalars.prefix(48)),
                     artist: String($0.artist.unicodeScalars.prefix(36)), artwork: $0.artwork)
            }
            data = try encoder.encode(preview)
        }
        for index in preview.indices.reversed() where data.count > budget {
            preview[index].artwork = nil
            data = try encoder.encode(preview)
        }
        return data
    }
}

nonisolated struct WatchMusicTrack: Codable, Equatable, Identifiable, Sendable {
    let id: Int64
    let title: String
    let artist: String
    var album: String? = nil
    var durationMS: Int? = nil
    var trackNumber: Int? = nil
    var albumID: Int64? = nil
    var disc: Int? = nil
    var artists: [String]? = nil
}

nonisolated struct WatchMusicPlaylist: Codable, Equatable, Identifiable, Sendable {
    let id: Int64
    let name: String
    var tracks: [Int64]
}

nonisolated struct WatchCatalog: Codable, Equatable, Sendable {
    var tracks: [WatchMusicTrack] = []
    var playlists: [WatchMusicPlaylist] = []
    var updatedAt: Date = .distantPast
    var favoriteReceipt: UUID? = nil

    mutating func setFavorite(_ id: Int64, enabled: Bool) {
        if !playlists.contains(where: { $0.id == 0 }) {
            playlists.insert(.init(id: 0, name: "", tracks: []), at: 0)
        }
        guard let index = playlists.firstIndex(where: { $0.id == 0 }) else { return }
        if enabled {
            if !playlists[index].tracks.contains(id) { playlists[index].tracks.append(id) }
        } else {
            playlists[index].tracks.removeAll { $0 == id }
        }
    }
}

// User info is delivered in order. A catalog in transit can predate the last offline edit.
nonisolated struct WatchFavoriteChanges: Codable, Sendable {
    private(set) var values: [Int64: Bool] = [:]
    private(set) var latest: UUID?

    mutating func record(_ id: Int64, enabled: Bool, token: UUID) {
        values[id] = enabled
        latest = token
    }

    mutating func reconcile(_ catalog: inout WatchCatalog) {
        if let latest, latest == catalog.favoriteReceipt {
            self = WatchFavoriteChanges()
            return
        }
        for (id, enabled) in values { catalog.setFavorite(id, enabled: enabled) }
    }
}

nonisolated struct WatchMusicWord: Codable, Equatable, Sendable {
    let text: String
    let start: Double
    let end: Double
}

nonisolated struct WatchMusicVocal: Codable, Equatable, Sendable {
    let time: Double
    let duration: Double?
    let text: String
    let translation: String?
    let words: [WatchMusicWord]
    let before: Bool
}

nonisolated struct WatchMusicLyric: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let time: Double
    let text: String
    var translation: String? = nil
    var duration: Double? = nil
    var words: [WatchMusicWord]? = nil
    var romanization: String? = nil
    var romanizedWords: [WatchMusicWord]? = nil
    var background: WatchMusicVocal? = nil
    var secondary: Bool? = nil
}

nonisolated struct WatchOfflineTrack: Codable, Equatable, Sendable, Identifiable {
    let track: WatchMusicTrack
    var lyrics: [WatchMusicLyric] = []

    // Nil for tracks installed by earlier releases.
    var audioVersion: UUID? = nil
    var id: Int64 { track.id }
    var audioExtension: String? = nil
    var quality: String? = nil
    var artwork: Data? = nil
    static let originals: Set<String> = ["flac", "m4a", "alac", "wav", "wave", "aif", "aiff", "caf", "aifc", "mp4"]
    var fileExtension: String {
        guard let ext = audioExtension, Self.originals.contains(ext) else { return "m4a" }
        return ext
    }
    var audioName: String { (audioVersion.map { "\(id)-\($0.uuidString)" } ?? "\(id)") + "." + fileExtension }
    var artworkName: String { audioName + ".jpg" }
}

nonisolated struct WatchMusicCommand: Codable, Sendable {
    enum Action: String, Codable, Sendable {
        case syncOffline, favorite, catalog, recent
    }

    let action: Action
    var trackID: Int64? = nil
    var trackIDs: [Int64] = []
    var requestID: UUID? = nil
    var enabled: Bool? = nil
}

nonisolated struct WatchTransferUpdate: Codable, Sendable {
    static let key = "watchTransferUpdate"
    enum Phase: String, Codable, Sendable {
        case waiting, preparing, sending, saving, failed, installed
    }
    let requestID: UUID
    let id: Int64
    var phase: Phase = .waiting
    var fraction: Double = 0

    // File delivery and live messages arrive independently. Only the watch
    // can confirm a playable file and a committed library entry.
    mutating func receive(_ update: Self) {
        guard requestID == update.requestID, id == update.id, phase != .installed,
              phase != .failed, update.fraction.isFinite else { return }
        switch update.phase {
        case .preparing where phase == .waiting: phase = .preparing
        case .sending where phase != .saving:
            phase = .sending
            fraction = max(fraction, min(0.99, update.fraction))
        case .saving:
            phase = .saving
            fraction = 0.99
        case .failed: phase = .failed
        default: break
        }
    }
}
