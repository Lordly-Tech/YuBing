import Combine
import Foundation

@MainActor
final class WatchPlaybackCoordinator: ObservableObject {
    let standalone: WatchPlaybackStore

    private var cancellables: Set<AnyCancellable> = []

    let library: WatchConnectivityStore
    @Published private(set) var selection = 0

    init(standalone: WatchPlaybackStore, library: WatchConnectivityStore) {
        self.standalone = standalone
        self.library = library
        library.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        standalone.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    var song: WatchSong? {
        library.onWatch ? standalone.currentSong : library.phoneSong
    }

    var queue: [WatchSong] {
        library.onWatch ? standalone.queue : library.phoneQueue
    }

    var currentIndex: Int {
        library.onWatch ? standalone.currentIndex : (library.phoneQueue.firstIndex { $0.id == library.phone.currentTrackID } ?? -1)
    }

    var playbackOrderIndices: [Int] {
        library.onWatch ? standalone.playbackOrderIndices : Array(library.phoneQueue.indices)
    }

    var isPlaying: Bool {
        library.onWatch ? standalone.isPlaying : (library.isPhoneReachable && library.phone.isPlaying)
    }

    var duration: TimeInterval {
        library.onWatch ? standalone.duration : library.phone.duration
    }

    var repeatMode: WatchRepeatMode {
        library.onWatch ? standalone.repeatMode : (WatchRepeatMode(rawValue: library.phone.repeatMode ?? "") ?? .off)
    }

    var isShuffled: Bool {
        library.onWatch ? standalone.isShuffled : (library.phone.isShuffled ?? false)
    }

    var volume: Double {
        standalone.volume
    }

    var isLoading: Bool {
        library.onWatch ? standalone.isLoading : false
    }

    var errorMessage: String? {
        standalone.errorMessage
    }

    var effectiveStreamingQuality: WatchStreamingQuality? {
        library.onWatch ? standalone.effectiveStreamingQuality : library.phone.quality.flatMap(WatchStreamingQuality.init(rawValue:))
    }

    func position(at date: Date = Date()) -> TimeInterval {
        library.onWatch ? standalone.position(at: date) : library.remotePosition(at: date)
    }

    func switchDevice() {
        if library.onWatch { standalone.leaveWatchPlayback() }
        library.changeSource()
        selection &+= 1
    }

    func play(_ song: WatchSong, in songs: [WatchSong]? = nil) async {
        if library.onWatch {
            selection &+= 1
            await standalone.play(song, in: songs)
        } else {
            let list = songs ?? []
            let index = list.firstIndex { $0.id == song.id } ?? 0
            let start = max(0, min(index - 50, list.count - 500))
            let ids = list.dropFirst(start).prefix(500).map(\.id)
            if library.sendToPhone(.init(action: .play, trackID: song.id, trackIDs: ids)) {
                selection &+= 1
            }
        }
    }

    func togglePlayback() {
        guard library.onWatch else { library.sendToPhone(.init(action: .toggle)); return }
        standalone.togglePlayback()
    }

    func previous() async {
        guard library.onWatch else { library.sendToPhone(.init(action: .previous)); return }
        await standalone.previous()
    }

    func next() async {
        guard library.onWatch else { library.sendToPhone(.init(action: .next)); return }
        await standalone.next()
    }

    func seek(to position: TimeInterval) {
        guard library.onWatch else { library.sendToPhone(.init(action: .seek, position: position)); return }
        standalone.seek(to: position)
    }

    func playQueueItem(at index: Int) async {
        guard queue.indices.contains(index) else { return }
        if library.onWatch {
            selection &+= 1
            await standalone.playQueueItem(at: index)
        } else if library.sendToPhone(.init(action: .playFromQueue, trackID: queue[index].id)) {
            selection &+= 1
        }
    }

    func cycleRepeatMode() {
        setRepeatMode(repeatMode == .off ? .all : repeatMode == .all ? .one : .off)
    }

    func setRepeatMode(_ mode: WatchRepeatMode) {
        guard library.onWatch else { library.sendToPhone(.init(action: .mode, repeatMode: mode.rawValue)); return }
        standalone.setRepeatMode(mode)
    }

    func toggleShuffle() {
        setShuffleEnabled(!isShuffled)
    }

    func setShuffleEnabled(_ isEnabled: Bool) {
        guard library.onWatch else { library.sendToPhone(.init(action: .mode, enabled: isEnabled)); return }
        standalone.setShuffleEnabled(isEnabled)
    }

    func setPlaybackMode(
        isShuffled: Bool,
        repeatMode: WatchRepeatMode
    ) {
        guard library.onWatch else {
            library.sendToPhone(.init(action: .mode, enabled: isShuffled, repeatMode: repeatMode.rawValue))
            return
        }
        standalone.setPlaybackMode(
            isShuffled: isShuffled,
            repeatMode: repeatMode
        )
    }

    func setVolume(_ value: Double) {
        standalone.setVolume(value)
    }

    func reloadForSelectedQuality() async {
        await standalone.reloadForSelectedQuality()
    }

    func setRestoresLastSession(_ isEnabled: Bool) {
        standalone.setRestoresLastSession(isEnabled)
    }
}
