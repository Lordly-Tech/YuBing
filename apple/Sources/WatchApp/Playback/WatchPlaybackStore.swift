import AVFoundation
import Combine
import Foundation
import MediaPlayer
import UIKit

@MainActor
final class WatchPlaybackStore: ObservableObject {
    @Published private(set) var currentSong: WatchSong?
    @Published private var playbackQueue = WatchPlaybackQueue()
    @Published private(set) var isPlaying = false {
        didSet {
            if isPlaying, !oldValue, let id = currentSong?.id { api.recordRecentlyPlayed(id) }
        }
    }
    @Published private(set) var isLoading = false
    @Published private(set) var progress: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var repeatMode: WatchRepeatMode = .off
    @Published private(set) var volume: Double = 1
    @Published private(set) var errorMessage: String?
    @Published private(set) var effectiveStreamingQuality:
        WatchStreamingQuality?

    let sleepTimer = PlaybackSleepTimer()
    private var followsLibrary = true
    private var commands: [(MPRemoteCommand, Any)] = []
    private var lastPublishedCover: URL?
    private var nowPlayingCover: MPMediaItemArtwork?
    private let api: WatchConnectivityStore
    private var libraryUpdates: AnyCancellable?
    private let player = WatchAudioPlaybackEngine()
    private var clockTask: Task<Void, Never>?
    private var interruptionObserver: NSObjectProtocol?
    private var loadGeneration = 0
    private var lastPersistenceDate = Date.distantPast
    private var wasPlayingBeforeInterruption = false

    var queue: [WatchSong] {
        playbackQueue.songs
    }

    var currentIndex: Int {
        playbackQueue.currentIndex
    }

    var isShuffled: Bool {
        playbackQueue.isShuffled
    }

    var playbackOrderIndices: [Int] {
        playbackQueue.playbackOrderIndices
    }

    init(api: WatchConnectivityStore) {
        self.api = api
        volume = UserDefaults.standard.double(
            forKey: WatchPreferenceKey.volume
        )
        player.volume = Float(volume)
        restorePersistedSession()
        reconcileLibrary(api.localSongs)
        libraryUpdates = api.$offlineTracks.dropFirst().sink { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.reconcileLibrary(self.api.localSongs)
            }
        }
        observePlayer()
        observeAudioSession()
        sleepTimer.setExpirationHandler { [weak self] in self?.suspend() }
    }

    func play(
        _ song: WatchSong,
        in songs: [WatchSong]? = nil
    ) async {
        if let songs, !songs.isEmpty {
            followsLibrary = songs.map(\.id) == api.localSongs.map(\.id)
            let index =
                songs.firstIndex(where: { $0.id == song.id }) ?? 0
            let order = isShuffled ? shuffledIndices(songs, startingAt: index) : nil
            playbackQueue.replace(with: songs, startingAt: index, shuffleOrder: order)
        } else if let index = queue.firstIndex(where: { $0.id == song.id }) {
            playbackQueue.select(index: index)
        } else {
            followsLibrary = false
            playbackQueue.replace(with: [song], startingAt: 0, shuffleOrder: isShuffled ? [0] : nil)
        }
        currentSong = playbackQueue.currentSong
        await loadCurrentSong(
            autoplay: UserDefaults.standard.bool(
                forKey: WatchPreferenceKey.autoPlaySelection
            )
        )
    }

    func playQueueItem(at index: Int) async {
        guard playbackQueue.select(index: index) else { return }
        currentSong = playbackQueue.currentSong
        await loadCurrentSong(autoplay: true)
    }

    func togglePlayback() {
        guard api.onWatch, currentSong != nil, !isLoading else { return }
        if !player.hasCurrentItem {
            let restoredPosition = progress
            let generation = loadGeneration
            Task {
                guard api.onWatch, generation == loadGeneration else { return }
                await loadCurrentSong(
                    autoplay: true,
                    restorePosition: restoredPosition
                )
            }
        } else if isPlaying {
            let pausedPosition = position(at: Date())
            player.pause()
            isPlaying = false
            progress = pausedPosition
            persistSession()
        } else {
            let generation = loadGeneration
            isLoading = true
            Task {
                do {
                    try await activateAudio()
                    guard generation == loadGeneration else { return }
                    if player.currentTime >= player.duration { player.seek(to: 0) }
                    player.play()
                    isPlaying = player.isPlaying
                    publishNowPlaying()
                } catch {
                    guard generation == loadGeneration else { return }
                    errorMessage = error.localizedDescription
                }
                isLoading = false
            }
        }
    }

    func next() async {
        guard !queue.isEmpty else { return }
        guard playbackQueue.move(
            by: 1,
            wraps: repeatMode == .all
        ) else {
            player.pause()
            isPlaying = false
            persistSession()
            return
        }
        currentSong = playbackQueue.currentSong
        await loadCurrentSong(autoplay: true)
    }

    func previous() async {
        let behavior = WatchPreviousButtonBehavior(
            rawValue: UserDefaults.standard.string(
                forKey: WatchPreferenceKey.previousButtonBehavior
            ) ?? ""
        ) ?? .restartAfterFiveSeconds
        if behavior == .restartAfterFiveSeconds,
           position(at: Date()) > 5 {
            seek(to: 0)
            return
        }
        guard !queue.isEmpty else { return }
        guard playbackQueue.move(
            by: -1,
            wraps: repeatMode == .all
        ) else {
            return
        }
        currentSong = playbackQueue.currentSong
        await loadCurrentSong(autoplay: true)
    }

    func seek(to seconds: TimeInterval) {
        let target = max(0, min(seconds, duration))
        if player.hasCurrentItem { player.seek(to: target) }
        progress = target
        persistSession()
    }

    func cycleRepeatMode() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
        persistSession()
    }

    func setRepeatMode(_ mode: WatchRepeatMode) {
        repeatMode = mode
        persistSession()
    }

    private func shuffledIndices(_ songs: [WatchSong], startingAt index: Int) -> [Int] {
        guard songs.indices.contains(index) else { return [] }
        return [index] + songs.indices.filter { $0 != index }.shuffled()
    }

    func setShuffleEnabled(_ isEnabled: Bool) {
        guard isEnabled != isShuffled else { return }
        playbackQueue.setShuffleOrder(isEnabled ? shuffledIndices(queue, startingAt: currentIndex) : nil)
        persistSession()
    }

    func setPlaybackMode(
        isShuffled: Bool,
        repeatMode: WatchRepeatMode
    ) {
        setShuffleEnabled(isShuffled)
        self.repeatMode = repeatMode
        persistSession()
    }

    func setVolume(_ value: Double) {
        volume = min(max(value, 0), 1)
        player.volume = Float(volume)
        UserDefaults.standard.set(
            volume,
            forKey: WatchPreferenceKey.volume
        )
    }

    func position(at date: Date) -> TimeInterval {
        player.hasCurrentItem ? player.currentTime : progress
    }

    func reloadForSelectedQuality() async {
        guard currentSong != nil else { return }
        let currentPosition = position(at: Date())
        let shouldResume = isPlaying
        await loadCurrentSong(
            autoplay: shouldResume,
            restorePosition: currentPosition
        )
    }

    func setRestoresLastSession(_ isEnabled: Bool) {
        if isEnabled {
            persistSession()
        } else {
            UserDefaults.standard.removeObject(
                forKey: WatchPersistedPlaybackSession.storageKey
            )
        }
    }

    private func loadCurrentSong(
        autoplay: Bool,
        restorePosition: TimeInterval? = nil
    ) async {
        guard let currentSong else { return }
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        isPlaying = false
        player.unload()
        wasPlayingBeforeInterruption = false
        duration = currentSong.duration
        progress = min(max(restorePosition ?? 0, 0), max(duration, 0))
        errorMessage = nil
        effectiveStreamingQuality = nil

        do {
            let source = try api.playbackSource(for: currentSong)
            if autoplay { try await activateAudio() }
            guard generation == loadGeneration else { return }
            effectiveStreamingQuality = source.quality
            try await player.load(source.url, startAt: progress, autoplay: autoplay)
            guard generation == loadGeneration else { return }
            duration = player.duration
            progress = player.currentTime
            isLoading = false
            isPlaying = player.isPlaying
            persistSession()
        } catch {
            guard generation == loadGeneration else { return }
            isLoading = false
            isPlaying = false
            player.unload()
            clearNowPlaying()
            errorMessage = error.localizedDescription
        }
    }

    func clearError() { errorMessage = nil }

    func suspend() {
        loadGeneration &+= 1
        wasPlayingBeforeInterruption = false
        progress = position(at: Date())
        isLoading = false
        player.pause()
        isPlaying = false
        persistSession()
    }

    private func reconcileLibrary(_ songs: [WatchSong]) {
        let available = Dictionary(uniqueKeysWithValues: songs.map { ($0.id, $0) })
        let matched = queue.compactMap { available[$0.id] }
        if matched.isEmpty { followsLibrary = true }
        let next = followsLibrary ? songs : matched
        let selected = next.firstIndex { $0.id == currentSong?.id }
        let replaced = selected.map { next[$0].album?.artworkURL != currentSong?.album?.artworkURL } ?? false
        if replaced, player.hasCurrentItem || isLoading {
            let resume = isPlaying
            suspend()
            player.unload()
            let generation = loadGeneration
            Task {
                guard generation == loadGeneration, api.onWatch else { return }
                await loadCurrentSong(autoplay: resume, restorePosition: progress)
            }
        }
        if selected == nil {
            suspend()
            player.unload()
            clearNowPlaying()
            progress = 0
        }
        if next != queue {
            let order = isShuffled ? shuffledIndices(next, startingAt: selected ?? 0) : nil
            playbackQueue.replace(with: next, startingAt: selected ?? 0, shuffleOrder: order)
            currentSong = playbackQueue.currentSong
            if next.isEmpty {
                clearNowPlaying()
                UserDefaults.standard.removeObject(forKey: WatchPersistedPlaybackSession.storageKey)
            } else { persistSession() }
        }
        if !player.hasCurrentItem { duration = currentSong?.duration ?? 0 }
        effectiveStreamingQuality = currentSong.flatMap { try? api.playbackSource(for: $0).quality }
    }

    func leaveWatchPlayback() {
        sleepTimer.cancel()
        suspend()
        clearNowPlaying()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func clearNowPlaying() {
        guard !commands.isEmpty else { return }
        for (command, token) in commands { command.removeTarget(token) }
        commands.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        nowPlayingCover = nil
        lastPublishedCover = nil
    }

    private func publishNowPlaying() {
        guard api.onWatch, let song = currentSong, player.hasCurrentItem else { return }
        if commands.isEmpty {
            guard isPlaying else { return }
            registerPlaybackCommands()
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.name,
            MPMediaItemPropertyArtist: song.artistText,
            MPMediaItemPropertyAlbumTitle: song.album?.name ?? "",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if lastPublishedCover != song.album?.artworkURL {
            lastPublishedCover = song.album?.artworkURL
            nowPlayingCover = nil
            if let url = lastPublishedCover, let image = UIImage(contentsOfFile: url.path) {
                nowPlayingCover = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            }
        }
        if let nowPlayingCover { info[MPMediaItemPropertyArtwork] = nowPlayingCover }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func registerPlaybackCommands() {
        let center = MPRemoteCommandCenter.shared()
        func bind(_ command: MPRemoteCommand, action: @escaping @MainActor (WatchPlaybackStore) async -> Void) {
            let token = command.addTarget { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.api.onWatch else { return }
                    await action(self)
                }
                return .success
            }
            commands.append((command, token))
        }
        bind(center.playCommand) { if !$0.isPlaying { $0.togglePlayback() } }
        bind(center.pauseCommand) { if $0.isPlaying { $0.togglePlayback() } }
        bind(center.togglePlayPauseCommand) { $0.togglePlayback() }
        bind(center.nextTrackCommand) { await $0.next() }
        bind(center.previousTrackCommand) { await $0.previous() }
        let seek = center.changePlaybackPositionCommand
        let token = seek.addTarget { [weak self] event in
            guard let seconds = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime,
                  seconds.isFinite else { return .commandFailed }
            Task { @MainActor in
                guard let self, self.api.onWatch else { return }
                self.seek(to: seconds)
            }
            return .success
        }
        commands.append((seek, token))
    }

    private func activateAudio() async throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            session.activate(options: []) { activated, error in
                if let error { continuation.resume(throwing: error) }
                else if activated { continuation.resume() }
                else { continuation.resume(throwing: CocoaError(.featureUnsupported)) }
            }
        }
    }

    deinit {
        clockTask?.cancel()
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
    }

    private func observePlayer() {
        clockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
                guard let self else { return }
                guard self.player.hasCurrentItem,
                      self.player.isPlaying || self.isPlaying else { continue }
                // TimelineView reads the audio clock directly. Do not redraw the entire app for every frame.
                if self.isPlaying != self.player.isPlaying { self.isPlaying = self.player.isPlaying }
                if Date().timeIntervalSince(self.lastPersistenceDate) >= 5 { self.persistSession() }
            }
        }
        player.onEnded = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.player.isPlaying, self.api.onWatch else { return }
                self.isPlaying = false
                if self.repeatMode == .one {
                    self.seek(to: 0)
                    self.player.play()
                    self.isPlaying = self.player.isPlaying
                    self.publishNowPlaying()
                } else { await self.next() }
            }
        }
        player.onFailure = { [weak self] error in
            self?.isPlaying = false
            self?.isLoading = false
            self?.player.unload()
            self?.clearNowPlaying()
            self?.errorMessage = error.localizedDescription
        }
    }

    private func observeAudioSession() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let rawType = notification.userInfo?[
                AVAudioSessionInterruptionTypeKey
            ] as? UInt
            let rawOptions = notification.userInfo?[
                AVAudioSessionInterruptionOptionKey
            ] as? UInt ?? 0
            Task { @MainActor [weak self] in
                guard let rawType else { return }
                self?.handleAudioInterruption(
                    rawType: rawType,
                    rawOptions: rawOptions
                )
            }
        }
    }

    private func handleAudioInterruption(
        rawType: UInt,
        rawOptions: UInt
    ) {
        guard let type = AVAudioSession.InterruptionType(
            rawValue: rawType
        ) else {
            return
        }

        guard api.onWatch, player.hasCurrentItem else { return }
        switch type {
        case .began:
            wasPlayingBeforeInterruption = isPlaying
            progress = position(at: Date())

            player.pause()
            isPlaying = false
            persistSession()
        case .ended:
            let shouldResume = AVAudioSession.InterruptionOptions(
                rawValue: rawOptions
            )
            .contains(.shouldResume)
            if api.onWatch, wasPlayingBeforeInterruption,
               shouldResume,
               UserDefaults.standard.bool(
                forKey: WatchPreferenceKey.resumesAfterInterruption
               ) {
                player.play()
                isPlaying = player.isPlaying
                publishNowPlaying()
            }
            wasPlayingBeforeInterruption = false
        @unknown default:
            break
        }
    }

    private func restorePersistedSession() {
        guard UserDefaults.standard.bool(
            forKey: WatchPreferenceKey.restoresLastSession
        ),
        let data = UserDefaults.standard.data(
            forKey: WatchPersistedPlaybackSession.storageKey
        ),
        let session = try? JSONDecoder().decode(
            WatchPersistedPlaybackSession.self,
            from: data
        ),
        !session.queue.isEmpty else {
            return
        }

        playbackQueue.restore(
            songs: session.queue,
            currentIndex: session.currentIndex,
            isShuffled: session.isShuffled,
            shuffledOrder: session.shuffledOrder ?? []
        )
        currentSong = playbackQueue.currentSong
        duration = currentSong?.duration ?? 0
        progress = min(max(session.progress, 0), duration)

        followsLibrary = session.followsLibrary ?? false
        repeatMode =
            WatchRepeatMode(rawValue: session.repeatMode) ?? .off
    }

    private func persistSession() {
        if player.hasCurrentItem { publishNowPlaying() }
        lastPersistenceDate = Date()
        guard UserDefaults.standard.bool(
            forKey: WatchPreferenceKey.restoresLastSession
        ),
        !queue.isEmpty else {
            return
        }
        let session = WatchPersistedPlaybackSession(
            queue: queue,
            currentIndex: currentIndex,
            progress: position(at: Date()),
            repeatMode: repeatMode.rawValue,
            isShuffled: isShuffled,
            shuffledOrder: playbackQueue.shuffledOrder,
            followsLibrary: followsLibrary
        )
        guard let data = try? JSONEncoder().encode(session) else { return }
        UserDefaults.standard.set(
            data,
            forKey: WatchPersistedPlaybackSession.storageKey
        )
    }
}

private struct WatchPersistedPlaybackSession: Codable {
    static let storageKey = "melox.watch.playbackSession"

    let queue: [WatchSong]
    let currentIndex: Int
    let progress: TimeInterval
    let repeatMode: String
    let isShuffled: Bool
    let shuffledOrder: [Int]?
    let followsLibrary: Bool?
}
