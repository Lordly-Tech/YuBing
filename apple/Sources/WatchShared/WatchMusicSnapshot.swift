import Foundation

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

// The file and the player context can arrive in either order, including after a seek or track change.
nonisolated struct WatchLyricsDocument: Codable, Equatable, Sendable {
    let trackID: Int64
    let token: UUID
    let lines: [WatchMusicLyric]

    func matches(_ snapshot: WatchMusicSnapshot) -> Bool {
        trackID == snapshot.currentTrackID && token == snapshot.lyricsToken
    }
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

nonisolated struct WatchMusicSnapshot: Codable, Equatable, Sendable {
    var tracks: [WatchMusicTrack] = []
    var queue: [WatchMusicTrack] = []
    var lyrics: [WatchMusicLyric] = []
    var currentTrackID: Int64?
    var currentTitle = ""
    var currentArtist = ""
    var isPlaying = false
    var progress: Double = 0
    var duration: Double = 0
    var updatedAt = Date.distantPast
    var isShuffled: Bool? = nil
    var repeatMode: String? = nil
    var artwork: Data? = nil
    var quality: String? = nil

    var lyricsToken: UUID? = nil

    static let empty = WatchMusicSnapshot()

    func position(at date: Date) -> Double {
        let elapsed = isPlaying ? max(0, date.timeIntervalSince(updatedAt)) : 0
        let value = max(0, progress + elapsed)
        return duration > 0 ? min(value, duration) : value
    }
}

nonisolated struct WatchMusicCommand: Codable, Sendable {
    enum Action: String, Codable, Sendable {
        case play, playFromQueue, toggle, next, previous, seek, syncOffline, mode, favorite, catalog
    }

    let action: Action
    var trackID: Int64? = nil
    var position: Double? = nil
    var trackIDs: [Int64] = []
    var enabled: Bool? = nil
    var repeatMode: String? = nil
}
