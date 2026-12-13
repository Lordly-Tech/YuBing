import Foundation

struct PlaybackSnapshot: Codable, Equatable {
    let paths: [String]
    let currentIndex: Int
    let shuffleOrder: [Int]?
    let repeatMode: String
    let position: TimeInterval

    init(queue: PlaybackQueue, repeatMode: RepeatMode, position: TimeInterval) {
        paths = queue.songs.map(\.id)
        currentIndex = queue.currentIndex
        shuffleOrder = queue.isShuffled ? queue.persistedShuffleOrder : nil
        self.repeatMode = repeatMode.rawValue
        self.position = position.isFinite ? max(0, position) : 0
    }

    func restored(using tracks: [String: LocalTrack]) -> (PlaybackQueue, RepeatMode, TimeInterval)? {
        // Keep queue occurrences distinct, even when the same file appears twice.
        var oldToNew: [Int: Int] = [:]
        var songs: [LocalTrack] = []
        for (index, path) in paths.enumerated() {
            if let track = tracks[path] { oldToNew[index] = songs.count; songs.append(track) }
        }
        guard !songs.isEmpty else { return nil }
        let selected = oldToNew[currentIndex]
        let next = oldToNew.keys.sorted().first { $0 >= currentIndex }.flatMap { oldToNew[$0] }
        var queue = PlaybackQueue()
        queue.restore(songs: songs, currentIndex: selected ?? next ?? songs.count - 1,
                      isShuffled: shuffleOrder != nil,
                      shuffledOrder: shuffleOrder?.compactMap { oldToNew[$0] } ?? [])
        return (queue, RepeatMode(rawValue: repeatMode) ?? .off, selected == nil ? 0 : position)
    }
}
