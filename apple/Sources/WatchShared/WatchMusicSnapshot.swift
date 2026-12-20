import Foundation

nonisolated struct WatchMusicTrack: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let title: String
    let artist: String
}

nonisolated struct WatchMusicLyric: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let time: Double
    let text: String
}

nonisolated struct WatchMusicSnapshot: Codable, Equatable, Sendable {
    var tracks: [WatchMusicTrack] = []
    var queue: [WatchMusicTrack] = []
    var lyrics: [WatchMusicLyric] = []
    var currentTrackID: Int?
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
        case play, playFromQueue, toggle, next, previous, seek
    }

    let action: Action
    var trackID: Int? = nil
    var position: Double? = nil
}
