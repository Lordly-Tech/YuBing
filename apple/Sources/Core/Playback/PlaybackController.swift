import AVFoundation
import Foundation
import MediaPlayer
import Observation
import UIKit

@MainActor @Observable
final class PlaybackController {
    let paths: LibraryPaths
    private(set) var queue = PlaybackQueue()
    private(set) var repeatMode: RepeatMode = .off
    private(set) var duration: TimeInterval = 0
    private(set) var clock = PlaybackTimelineClock()
    private(set) var isPlaying = false
    private(set) var isLoading = false
    private(set) var wantsPlayback = false
    private(set) var lyrics = LocalLyrics()
    private(set) var lyricsLoading = false
    private(set) var seekRevision = 0
    private(set) var sleepUntil: Date?
    var failure: String?

    @ObservationIgnored var onPlay: ((LocalTrack) -> Void)?
    @ObservationIgnored private let audio = AVPlayer()
    @ObservationIgnored private let disk: LibraryDisk
    @ObservationIgnored private var didRestore = false
    @ObservationIgnored private var observation: NSKeyValueObservation?
    @ObservationIgnored private var controlStatus: NSKeyValueObservation?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var itemTokens: [NSObjectProtocol] = []
    @ObservationIgnored private var sessionTokens: [NSObjectProtocol] = []
    @ObservationIgnored private var remoteTokens: [(MPRemoteCommand, Any)] = []
    @ObservationIgnored private var lyricTask: Task<Void, Never>?
    @ObservationIgnored private var pendingSeek: TimeInterval?
    @ObservationIgnored private var seekToken = 0
    @ObservationIgnored private var isSeeking = false
    @ObservationIgnored private var didBeginTrack = false
    @ObservationIgnored private var canResumeAfterInterruption = false
    @ObservationIgnored private var publishesNowPlaying = false
    @ObservationIgnored private var nowPlayingArtwork: MPMediaItemArtwork?
    @ObservationIgnored private var lastSaved = Date.distantPast
    @ObservationIgnored private var failed = false
    @ObservationIgnored private var reachedEnd = false

    init(paths: LibraryPaths, disk: LibraryDisk) {
        self.paths = paths
        self.disk = disk
        // MeloX separates its playback clock from its engine. Use the same clock with a local AVPlayer.
        audio.actionAtItemEnd = .pause
        audio.automaticallyWaitsToMinimizeStalling = false
        controlStatus = audio.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.updatePlaybackState() }
        }
        timeObserver = audio.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) {
            [weak self] time in Task { @MainActor in self?.sample(time) }
        }
        bindSystemSession()
    }

    var track: LocalTrack? { queue.currentSong }
    var isShuffled: Bool { queue.isShuffled }
    var position: TimeInterval { clock.position(duration: duration) }
    var canAdvance: Bool { queue.canMove(by: 1, wraps: repeatMode == .all) }
    var canGoBack: Bool { track != nil }
    var upcomingIndices: [Int] { queue.upcomingIndices(wraps: repeatMode == .all) }
    private var snapshotURL: URL { paths.support.appendingPathComponent("queue.json") }

    func restore(using tracks: [String: LocalTrack]) {
        guard !didRestore else { return }
        didRestore = true
        guard queue.songs.isEmpty,
              let data = try? Data(contentsOf: snapshotURL),
              let saved = try? JSONDecoder().decode(PlaybackSnapshot.self, from: data),
              let (restored, mode, position) = saved.restored(using: tracks) else { return }
        queue = restored
        repeatMode = mode
        loadCurrent(at: position, autoplay: false)
    }

    func play(_ selection: LocalTrack, within songs: [LocalTrack], shuffled: Bool? = nil) {
        let songs = songs.contains(where: { $0.id == selection.id }) ? songs : [selection]
        let index = songs.firstIndex { $0.id == selection.id } ?? 0
        let shuffle = (shuffled ?? isShuffled) ? Self.order(for: songs.count, first: index) : nil
        queue.replace(with: songs, startingAt: index, shuffleOrder: shuffle)
        loadCurrent(autoplay: true)
    }

    func selectQueued(at index: Int) {
        guard queue.select(index: index) else { return }
        loadCurrent(autoplay: true)
    }

    func enqueue(_ song: LocalTrack, next: Bool) {
        let wasEmpty = queue.songs.isEmpty
        if next { queue.insertNext(song) } else { queue.append(song) }
        if wasEmpty { loadCurrent(autoplay: false) }
        else { updateNowPlaying(); persist() }
    }

    func moveUpcoming(from source: IndexSet, to destination: Int) {
        queue.moveUpcomingSongs(fromOffsets: source, toOffset: destination, wraps: repeatMode == .all)
        persist()
    }

    func removeUpcoming(at index: Int) {
        queue.removeUpcoming(at: index)
        updateNowPlaying()
        persist()
    }

    func toggleShuffle() {
        guard !queue.songs.isEmpty else { return }
        queue.setShuffleOrder(isShuffled ? nil : Self.order(for: queue.songs.count, first: queue.currentIndex))
        updateNowPlaying()
        persist()
    }

    func cycleRepeat() {
        repeatMode = switch repeatMode { case .off: .all; case .all: .one; case .one: .off }
        updateNowPlaying()
        persist()
    }

    func togglePlayback() { if wantsPlayback || isPlaying { pause() } else { resume() } }

    func resume() {
        guard track != nil, !wantsPlayback else { return }
        if failed { loadCurrent(autoplay: true); return }
        wantsPlayback = true
        publishesNowPlaying = true
        if reachedEnd || (duration > 0 && position >= duration - 0.025) {
            seek(to: 0)
        } else if audio.currentItem?.status == .readyToPlay, !isSeeking {
            beginOutput()
        }
        updateNowPlaying()
    }

    func pause() {
        canResumeAfterInterruption = false
        wantsPlayback = false
        audio.pause()
        sampleNow(active: false)
        isPlaying = false
        updateNowPlaying()
        persist()
    }

    func next() {
        guard queue.move(by: 1, wraps: repeatMode == .all) else { return }
        loadCurrent(autoplay: true)
    }

    func previous() {
        if position > 3 || !queue.canMove(by: -1, wraps: repeatMode == .all) { seek(to: 0); return }
        if queue.move(by: -1, wraps: repeatMode == .all) { loadCurrent(autoplay: true) }
    }

    func setSleepTimer(minutes: Int?) {
        sleepUntil = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
    }

    func seek(to position: TimeInterval) {
        guard let item = audio.currentItem, position.isFinite, !failed else { return }
        let target = duration > 0 ? min(max(0, position), duration) : max(0, position)
        pendingSeek = target
        clock.reanchor(to: target, rate: 0)
        reachedEnd = false
        seekRevision &+= 1
        guard item.status == .readyToPlay else { return }
        executeSeek(target, item: item)
    }

    func attachLyrics(_ url: URL, to track: LocalTrack) async {
        do {
            let result = try await disk.attachLyrics(url, to: track)
            if self.track?.id == track.id {
                lyricTask?.cancel()
                lyrics = result
                lyricsLoading = false
            }
        } catch { failure = error.localizedDescription }
    }

    func reloadLyrics() {
        guard let track else { return }
        loadLyrics(for: track)
    }

    func persist() {
        guard track != nil else { return }
        lastSaved = Date()
        let value = PlaybackSnapshot(queue: queue, repeatMode: repeatMode, position: position)
        try? FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
        try? JSONEncoder().encode(value).write(to: snapshotURL, options: .atomic)
    }

    private static func order(for count: Int, first: Int) -> [Int] {
        [first] + (0..<count).filter { $0 != first }.shuffled()
    }

    private func loadCurrent(at position: TimeInterval = 0, autoplay: Bool) {
        guard let track else { return }
        seekToken &+= 1
        observation = nil
        itemTokens.forEach { NotificationCenter.default.removeObserver($0) }
        itemTokens.removeAll()
        audio.currentItem?.cancelPendingSeeks()
        audio.pause()
        audio.replaceCurrentItem(with: nil)
        wantsPlayback = autoplay
        isPlaying = false
        isLoading = true
        failed = false
        reachedEnd = false
        isSeeking = false
        canResumeAfterInterruption = false
        didBeginTrack = false
        failure = nil
        duration = track.duration
        let starting = max(0, position)
        pendingSeek = starting > 0 ? starting : nil
        clock.reanchor(to: starting, rate: 0)
        seekRevision &+= 1
        if autoplay { publishesNowPlaying = true }
        loadLyrics(for: track)
        nowPlayingArtwork = nil
        if let key = track.artworkKey, let image = UIImage(contentsOfFile: paths.artworkURL(key).path) {
            nowPlayingArtwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        updateNowPlaying()
        persist()
        do {
            let url = try paths.trackURL(track.id)
            guard FileManager.default.isReadableFile(atPath: url.path) else { throw LocalFileError.missingFile }
            let item = AVPlayerItem(url: url)
            audio.replaceCurrentItem(with: item)
            observation = item.observe(\.status, options: [.initial, .new]) { [weak self, weak item] _, _ in
                Task { @MainActor in if let item { self?.itemChanged(item) } }
            }
            let center = NotificationCenter.default
            itemTokens.append(center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self, weak item] _ in
                Task { @MainActor in if let item, self?.audio.currentItem === item { self?.finishTrack() } }
            })
            itemTokens.append(center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self, weak item] _ in
                Task { @MainActor in if let item, self?.audio.currentItem === item { self?.report(LocalFileError.audioUnavailable) } }
            })
        } catch { report(error) }
    }

    private func itemChanged(_ item: AVPlayerItem) {
        guard audio.currentItem === item else { return }
        switch item.status {
        case .readyToPlay:
            isLoading = false
            let length = item.duration.seconds
            if length.isFinite && length > 0 { duration = length }
            if let pendingSeek {
                let target = duration > 0 && pendingSeek >= duration ? 0 : pendingSeek
                executeSeek(target, item: item)
            } else if wantsPlayback { beginOutput() }
            updateNowPlaying()
        case .failed: report(LocalFileError.audioUnavailable)
        case .unknown: break
        @unknown default: report(LocalFileError.audioUnavailable)
        }
    }

    private func executeSeek(_ position: TimeInterval, item: AVPlayerItem) {
        seekToken &+= 1
        let token = seekToken
        isSeeking = true
        item.cancelPendingSeeks()
        audio.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) {
            [weak self, weak item] success in
            Task { @MainActor in
                guard let self, let item, self.audio.currentItem === item, self.seekToken == token else { return }
                self.isSeeking = false
                self.pendingSeek = nil
                let measured = self.audio.currentTime().seconds
                self.clock.reanchor(to: success ? position : measured, rate: 0)
                if self.wantsPlayback { self.beginOutput() }
                self.updatePlaybackState()
                self.persist()
            }
        }
    }

    private func beginOutput() {
        // MeloX's media session opts in to the playback category, which also supports silent mode and AirPlay.
        do {
            let session = AVAudioSession.sharedInstance()
            if session.category != .playback { try session.setCategory(.playback, mode: .default) }
            if audio.rate == 0 {
                try session.setActive(true)
                audio.play()
            }
        } catch { report(error) }
    }

    private func updatePlaybackState() {
        guard !isSeeking else { return }
        let isActive = wantsPlayback && audio.timeControlStatus == .playing
        guard isActive != isPlaying else { return }
        isPlaying = isActive
        sampleNow(active: isActive)
        if isActive, !didBeginTrack, let track {
            didBeginTrack = true
            onPlay?(track)
        }
        updateNowPlaying()
    }

    private func sample(_ time: CMTime) {
        guard audio.currentItem?.status == .readyToPlay, !isSeeking, pendingSeek == nil, time.seconds.isFinite else { return }
        if let sleepUntil, Date() >= sleepUntil {
            self.sleepUntil = nil
            if wantsPlayback { pause() }
        }
        if isPlaying {
            let measured = audio.currentTime().seconds
            guard measured.isFinite else { return }
            clock.synchronizePeriodic(to: measured, rate: Double(audio.rate), duration: duration)
            if Date().timeIntervalSince(lastSaved) > 10 { persist() }
        }
    }

    private func sampleNow(active: Bool) {
        let measured = pendingSeek ?? audio.currentTime().seconds
        clock.reanchor(to: measured.isFinite ? measured : position, rate: active ? Double(audio.rate) : 0)
    }

    private func finishTrack() {
        guard wantsPlayback else { return }
        if repeatMode == .one { seek(to: 0) }
        else if canAdvance { next() }
        else { reachedEnd = true; pause() }
    }

    private func report(_ error: Error) {
        audio.pause()
        isPlaying = false
        isLoading = false
        wantsPlayback = false
        failed = true
        clock.reanchor(to: position, rate: 0)
        failure = error.localizedDescription
        updateNowPlaying()
    }

    private func loadLyrics(for track: LocalTrack) {
        lyricTask?.cancel()
        lyrics = LocalLyrics()
        lyricsLoading = true
        lyricTask = Task { [weak self, disk] in
            let result = await disk.lyrics(for: track)
            guard !Task.isCancelled, let self, self.track?.id == track.id else { return }
            self.lyrics = result
            self.lyricsLoading = false
        }
    }

    private func bindSystemSession() {
        let remote = MPRemoteCommandCenter.shared()
        func add(_ command: MPRemoteCommand, _ handler: @escaping (PlaybackController) -> Void) {
            let token = command.addTarget { [weak self] _ in
                Task { @MainActor in if let self { handler(self) } }
                return .success
            }
            remoteTokens.append((command, token))
        }
        add(remote.playCommand) { $0.resume() }
        add(remote.pauseCommand) { $0.pause() }
        add(remote.togglePlayPauseCommand) { $0.togglePlayback() }
        add(remote.nextTrackCommand) { $0.next() }
        add(remote.previousTrackCommand) { $0.previous() }
        let change = remote.changePlaybackPositionCommand
        remoteTokens.append((change, change.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in self?.seek(to: position) }
            return .success
        }))
        let nc = NotificationCenter.default
        sessionTokens.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notification in
            let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor in self?.interrupted(type: type, options: options) }
        })
        sessionTokens.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notification in
            guard notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            Task { @MainActor in if self?.wantsPlayback == true { self?.pause() } }
        })
        sessionTokens.append(nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in if let self { self.loadCurrent(at: self.position, autoplay: false) } }
        })
    }

    private func interrupted(type: UInt?, options: UInt) {
        guard let type, let interruption = AVAudioSession.InterruptionType(rawValue: type) else { return }
        switch interruption {
        case .began:
            let wasPlaying = wantsPlayback
            if wasPlaying { pause() }
            canResumeAfterInterruption = wasPlaying
        case .ended:
            let shouldResume = canResumeAfterInterruption && AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
            canResumeAfterInterruption = false
            if shouldResume { resume() }
        @unknown default: break
        }
    }

    private func updateNowPlaying() {
        let remote = MPRemoteCommandCenter.shared()
        remote.playCommand.isEnabled = track != nil
        remote.pauseCommand.isEnabled = track != nil
        remote.togglePlayPauseCommand.isEnabled = track != nil
        remote.previousTrackCommand.isEnabled = track != nil
        remote.nextTrackCommand.isEnabled = canAdvance
        remote.changePlaybackPositionCommand.isEnabled = duration > 0 && !failed
        guard publishesNowPlaying, let track else { return }
        var info: [String: Any] = [MPMediaItemPropertyTitle: track.title,
                                   MPMediaItemPropertyArtist: track.artistTitle,
                                   MPMediaItemPropertyAlbumTitle: track.albumTitle,
                                   MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
                                   MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
                                   MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
                                   MPNowPlayingInfoPropertyPlaybackQueueIndex: queue.currentIndex,
                                   MPNowPlayingInfoPropertyPlaybackQueueCount: queue.songs.count,
                                   MPNowPlayingInfoPropertyIsLiveStream: false]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let nowPlayingArtwork { info[MPMediaItemPropertyArtwork] = nowPlayingArtwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
