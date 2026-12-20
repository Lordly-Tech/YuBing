import Foundation

nonisolated struct WatchMusicTrack: Codable, Equatable, Identifiable, Sendable {
    let id: Int64
    let title: String
    let artist: String
}

nonisolated struct WatchMusicLyric: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let time: Double
    let text: String
    var translation: String? = nil
}

nonisolated struct WatchOfflineTrack: Codable, Equatable, Sendable, Identifiable {
    let track: WatchMusicTrack
    var lyrics: [WatchMusicLyric] = []

    var id: Int64 { track.id }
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

    static let empty = WatchMusicSnapshot()
}

nonisolated struct WatchMusicCommand: Codable, Sendable {
    enum Action: String, Codable, Sendable {
        case play, playFromQueue, toggle, next, previous, seek, syncOffline
    }

    let action: Action
    var trackID: Int64? = nil
    var position: Double? = nil
    var trackIDs: [Int64] = []
}
