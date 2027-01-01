import Foundation
import Observation
import OSLog

@MainActor
@Observable
final class PlayerStore {
    private static let beatAnalysisLogger = Logger(
        subsystem:
            Bundle.main.bundleIdentifier
                ?? "MeloX",
        category: "BeatNet"
    )

    private(set) var currentSong: Song?
    private(set) var isPlaying = false
    private(set) var progress: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var seekRevision = 0
    private(set) var isLoading = false
    private(set) var playbackIssue: PlaybackIssue?
    private(set) var volume: Double = 1
    private(set) var repeatMode: RepeatMode = .off
    private(set) var isAutoplayEnabled = false
    private(set) var isAutoMixEnabled = false
    private(set) var autoMixTransitionProgress: Double?
    private(set) var autoMixTransitionKind:
        AutoMixTransitionKind?
    private(set) var autoMixIncomingSongName: String?
    private(set) var queueModeIndicator:
        QueuePlaybackModeIndicator?
    private(set) var currentBeatTimeline:
        PlaybackBeatTimeline?
    private(set) var beatAnalysisStatus:
        PlaybackBeatAnalysisStatus = .idle
    private(set) var sleepTimer: PlaybackSleepTimer

    var currentAudioSpectrum: PlaybackAudioSpectrumSnapshot {
        engine.audioSpectrumSnapshot
    }

    @ObservationIgnored private var audioSpectrumObserverCount = 0

    func beginAudioSpectrumObservation() {
        audioSpectrumObserverCount += 1
        if audioSpectrumObserverCount == 1 {
            engine.setAudioSpectrumAnalysisEnabled(true)
        }
    }

    func endAudioSpectrumObservation() {
        guard audioSpectrumObserverCount > 0 else { return }
        audioSpectrumObserverCount -= 1
        if audioSpectrumObserverCount == 0 {
            engine.setAudioSpectrumAnalysisEnabled(false)
        }
    }

    private var playbackQueue = PlaybackQueue()
    var queue: [Song] { playbackQueue.songs }
    var currentIndex: Int { playbackQueue.currentIndex }
    var isShuffled: Bool { playbackQueue.isShuffled }
    var unplayedQueueIndices: [Int] {
        playbackQueue.upcomingIndices(wraps: false)
    }
    var upcomingQueueIndices: [Int] {
        playbackQueue.upcomingIndices(
            wraps: repeatMode == .all
        )
    }
    var queueModeBadgeSystemImage: String? {
        queueModeIndicator?.systemImage
    }
    var isAutoMixTransitioning: Bool {
        autoMixTransitionProgress != nil
    }
    var canPlayNext: Bool {
        isAutoplayEnabled || playbackQueue.canMove(by: 1, wraps: repeatMode == .all)
    }

    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let localMusic: LocalMusicLibrary

    @ObservationIgnored
    private let settings: AppSettings

    @ObservationIgnored
    private let engine: AudioPlaybackEngine

    @ObservationIgnored
    private let beatAnalyzer: AutoMixAudioAnalyzer

    @ObservationIgnored
    private let autoMixCoordinator:
        AutoMixPlaybackCoordinator

    @ObservationIgnored
    private let nowPlayingSession: NowPlayingSession

    @ObservationIgnored
    private let persistence: PlaybackPersistence

    @ObservationIgnored
    private var loadGeneration = 0

    @ObservationIgnored
    private var beatAnalysisGeneration = 0

    @ObservationIgnored
    private var beatAnalysisTask:
        Task<Void, Never>?

    @ObservationIgnored
    private var isResolvingSource = false

    @ObservationIgnored
    private var hasRestoredPlayback = false

    @ObservationIgnored
    private var shouldResumeAfterInterruption = false

    @ObservationIgnored
    private var lastPersistedSecond = -1

    @ObservationIgnored
    private var playbackTimelineClock = PlaybackTimelineClock()

    @ObservationIgnored
    private var hasRecordedCurrentStart = false

    @ObservationIgnored
    private var currentLoadShouldAutoplay = false

    /// Engine failures retried for this song before the unavailable alert.
    private var playbackRecoveryAttempts = 0

    private var currentPlaybackSource: PlaybackSource?
    var currentAudioFormat: String? { currentPlaybackSource?.format ?? currentSong.flatMap { library.network.track(for: $0.id)?.ext } }
    var lyricsSong: Song? {
        if let id = currentSong?.id, ServiceTrack.isRemote(id), currentPlaybackSource == nil { return nil }
        return currentSong
    }
    private(set) var currentAudioInfo: LocalAudioInfo?

    @ObservationIgnored
    private var nowPlayingLyricsSongID: Int?

    @ObservationIgnored
    private var nowPlayingLyrics: [LyricLine] = []

    func watchLyric(_ line: LyricLine, for id: Int) -> WatchMusicLyric {
        func time(_ timestamp: Double) -> Double { settings.lyricSeekTime(timestamp, for: id) }
        func word(_ syllable: LyricSyllable) -> WatchMusicWord {
            WatchMusicWord(text: syllable.text, start: time(syllable.startTime), end: time(syllable.endTime))
        }
        let background = line.backgroundVocal.map { vocal in
            WatchMusicVocal(time: time(vocal.time), duration: vocal.duration, text: vocal.text,
                            translation: vocal.translation, words: vocal.syllables.map(word),
                            before: vocal.position == .beforePrimary)
        }
        return WatchMusicLyric(id: line.id, time: time(line.time), text: line.text,
                               translation: line.translation, duration: line.duration,
                               words: line.syllables.isEmpty ? nil : line.syllables.map(word),
                               romanization: line.romanization,
                               romanizedWords: line.romanizationSyllables.isEmpty ? nil : line.romanizationSyllables.map(word),
                               background: background, secondary: line.agent?.alignment == .flipped ? true : nil)
    }

    var watchLyricsDocument: WatchLyricsDocument? {
        guard let id = currentSong?.id, id == nowPlayingLyricsSongID, !nowPlayingLyrics.isEmpty else { return nil }
        return WatchLyricsDocument(trackID: Int64(id), token: UUID(), lines: nowPlayingLyrics.map { watchLyric($0, for: id) })
    }

    var watchLyrics: [WatchMusicLyric] {
        guard let id = currentSong?.id, id == nowPlayingLyricsSongID, !nowPlayingLyrics.isEmpty else { return [] }
        let position = estimatedProgress() + songLyricOffset
        let activeIndex = nowPlayingLyrics.lastIndex { $0.time <= position } ?? 0
        // Keep the fallback stable for several lines while the full timed document travels separately.
        let start = max(0, activeIndex / 8 * 8 - 4)
        let end = min(nowPlayingLyrics.count, start + 16)
        return nowPlayingLyrics[start..<end].map {
            watchLyric($0, for: id)
        }
    }

    @ObservationIgnored
    private var publishedNowPlayingLyricID: LyricLine.ID?


    init(
        settings: AppSettings,
        library: LibraryStore,
        localMusic: LocalMusicLibrary = .shared,
        persistence: PlaybackPersistence? = nil
    ) {
        self.settings = settings
        self.library = library
        self.localMusic = localMusic
        self.persistence = persistence ?? PlaybackPersistence()
        let engine = AudioPlaybackEngine(
            equalizerConfiguration: settings.equalizer.configuration
        )
        self.engine = engine
        let beatAnalyzer = AutoMixAudioAnalyzer()
        self.beatAnalyzer = beatAnalyzer
        autoMixCoordinator = AutoMixPlaybackCoordinator(
            localMusic: localMusic,
            engine: engine,
            analyzer: beatAnalyzer
        )
        nowPlayingSession = NowPlayingSession(settings: settings, library: library)
        sleepTimer = PlaybackSleepTimer()
        bindEngine()
        bindAutoMixCoordinator()
        bindRemoteCommands()
        AudioPlaybackSessionConfigurator.preferredMixMode =
            settings.alwaysMixesWithOtherApps
            ? .mixWithOthers
            : .exclusive
        applyVolumeControlMode()
        sleepTimer.setExpirationHandler { [weak self] in
            guard let self else { return }
            self.setLocalPlaybackIntent(false)
            self.persistSnapshot()
        }
    }

    func restore() async {
        guard !hasRestoredPlayback else { return }
        hasRestoredPlayback = true
        guard let snapshot = persistence.load(), !snapshot.queue.isEmpty else { return }
        let tracks = Dictionary(library.allSongs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ids = snapshot.queue.map { library.canonicalID($0.id) }
        // Keep deliberate queue repeats of one ID, but merge old copies. Prefer
        // the currently playing copy so progress and shuffle position survive.
        var selectedOriginal: [Int: Int] = [:]
        if ids.indices.contains(snapshot.currentIndex) {
            selectedOriginal[ids[snapshot.currentIndex]] = snapshot.queue[snapshot.currentIndex].id
        }
        let survivingIndices = ids.indices.filter { index in
            let id = ids[index]
            guard tracks[id] != nil else { return false }
            let original = snapshot.queue[index].id
            if let chosen = selectedOriginal[id] { return chosen == original }
            selectedOriginal[id] = original
            return true
        }
        guard !survivingIndices.isEmpty else { return }
        let survivorOffsets = Dictionary(uniqueKeysWithValues: survivingIndices.enumerated().map { ($0.element, $0.offset) })
        let currentOffset = survivorOffsets[snapshot.currentIndex]
        playbackQueue.restore(
            songs: survivingIndices.compactMap { tracks[ids[$0]] },
            currentIndex: currentOffset ?? 0,
            isShuffled: snapshot.isShuffled,
            shuffledOrder: snapshot.shuffledOrder.compactMap { survivorOffsets[$0] }
        )
        repeatMode = RepeatMode(rawValue: snapshot.repeatMode) ?? .off
        volume = min(max(snapshot.volume, 0), 1)
        isAutoplayEnabled = snapshot.autoplayEnabled ?? false
        isAutoMixEnabled = snapshot.autoMixEnabled ?? false
        updateQueueModeIndicator(preferred: snapshot.queueModeIndicator.flatMap(QueuePlaybackModeIndicator.init(rawValue:)))
        applyVolumeControlMode()
        await loadCurrentSong(autoplay: false, startAt: currentOffset != nil ? snapshot.progress : 0)
    }

    func play(
        _ song: Song,
        in songs: [Song]? = nil,
        sourceID: Int? = nil,
        startAt: TimeInterval = 0
    ) async {
        if let songs, let index = songs.firstIndex(where: { $0.id == song.id }) {
            let order = isShuffled ? Self.shuffledIndices(songs, startingAt: index) : nil
            playbackQueue.replace(with: songs, startingAt: index, shuffleOrder: order)
        } else if let index = queue.firstIndex(where: { $0.id == song.id }) {
            _ = playbackQueue.select(index: index)
        } else {
            playbackQueue.replace(with: [song], startingAt: 0, shuffleOrder: isShuffled ? [0] : nil)
        }
        hasRecordedCurrentStart = false
        await loadCurrentSong(autoplay: true, startAt: startAt)
    }

    func playAll(_ songs: [Song], sourceID: Int? = nil, shuffled: Bool = false) async {
        guard !songs.isEmpty else { return }
        let order = shuffled || isShuffled ? Array(songs.indices).shuffled() : nil
        playbackQueue.replace(with: songs, startingAt: order?.first ?? 0, shuffleOrder: order)
        updateQueueModeIndicator(preferred: .shuffle)
        hasRecordedCurrentStart = false
        await loadCurrentSong(autoplay: true)
    }

    private static func shuffledIndices(_ songs: [Song], startingAt index: Int) -> [Int] {
        guard songs.indices.contains(index) else { return Array(songs.indices).shuffled() }
        return [index] + songs.indices.filter { $0 != index }.shuffled()
    }

    func togglePlayback() {
        guard currentSong != nil else { return }
        if isLoading || engine.hasCurrentItem {
            let shouldPlay = isLoading
                ? !currentLoadShouldAutoplay
                : !isPlaying
            setLocalPlaybackIntent(shouldPlay)
        } else {
            Task { @MainActor [weak self] in
                await self?.retry()
            }
        }
    }

    private func setLocalPlaybackIntent(_ shouldPlay: Bool) {
        currentLoadShouldAutoplay = shouldPlay
        if shouldPlay {
            playbackIssue = nil
            engine.play()
        } else {
            engine.pause()
            persistSnapshot()
        }
        updateNowPlayingState()
    }

    func retry() async {
        guard currentSong != nil else { return }
        await loadCurrentSong(
            autoplay: true,
            startAt: estimatedProgress()
        )
    }

    func dismissPlaybackIssue() {
        playbackIssue = nil
    }


    func next() async {
        guard !queue.isEmpty else { return }
        if !playbackQueue.canMove(by: 1, wraps: repeatMode == .all), isAutoplayEnabled {
            let queuedIDs = Set(queue.map(\.id))
            let sourceSongs: [Song]
            if let id = currentSong?.id, ServiceTrack.isRemote(id) { sourceSongs = library.network.songs(for: id) }
            else { sourceSongs = library.localSongs }
            let songs = sourceSongs.filter { !queuedIDs.contains($0.id) }
            if !songs.isEmpty {
                playbackQueue.append(contentsOf: isShuffled ? songs.shuffled() : songs)
            } else if !sourceSongs.isEmpty {
                let alternatives = sourceSongs.filter { $0.id != currentSong?.id }
                await playAll(alternatives.isEmpty ? sourceSongs : alternatives, shuffled: isShuffled)
                return
            }
        }
        guard playbackQueue.move(by: 1, wraps: repeatMode == .all) else {
            stopAtQueueEnd()
            return
        }
        hasRecordedCurrentStart = false
        await loadCurrentSong(autoplay: true)
    }

    func previous() async {
        guard !queue.isEmpty else { return }
        if settings.previousRestartsCurrentSong, progress > 5 {
            seek(to: 0)
            return
        }
        guard playbackQueue.canMove(by: -1, wraps: repeatMode == .all) else {
            seek(to: 0)
            return
        }
        guard playbackQueue.move(by: -1, wraps: repeatMode == .all) else { return }
        hasRecordedCurrentStart = false
        await loadCurrentSong(autoplay: true)
    }

    func playFromQueue(at index: Int) async {
        guard queue.indices.contains(index) else { return }
        guard playbackQueue.select(index: index) else { return }
        hasRecordedCurrentStart = false
        await loadCurrentSong(autoplay: true)
    }

    func reconcileLibrary() async {
        guard !queue.isEmpty, library.phase == .loaded else { return }
        var available = Dictionary(library.allSongs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for song in queue where available[song.id] == nil {
            available[song.id] = available[library.canonicalID(song.id)]
        }
        guard queue.contains(where: { available[$0.id] != $0 }) else { return }
        cancelAutoMixPreparation()
        playbackQueue.reconcile(with: available)
        let resume = isLoading ? currentLoadShouldAutoplay : isPlaying
        if let song = currentSong, let updated = available[song.id] {
            if updated.durationMS != song.durationMS {
                await loadCurrentSong(autoplay: resume, startAt: estimatedProgress())
                return
            }
            currentSong = updated
            nowPlayingSession.setSong(updated, duration: duration, queueIndex: currentIndex,
                                     queueCount: queue.count, lyricsDisplaySettings: nowPlayingLyricsDisplaySettings)
            updateNowPlayingState(forceNowPlayingLyrics: true)
            persistSnapshot()
            prepareAutoMixIfNeeded()
        } else if !queue.isEmpty {
            hasRecordedCurrentStart = false
            await loadCurrentSong(autoplay: resume)
        } else {
            loadGeneration += 1
            isResolvingSource = false
            currentLoadShouldAutoplay = false
            engine.unload()
            resetBeatAnalysis()
            currentSong = nil
            currentPlaybackSource = nil
            currentAudioInfo = nil
            playbackIssue = nil
            progress = 0
            duration = 0
            isLoading = false
            isPlaying = false
            reanchorPlaybackTimeline(to: 0, rate: 0)
            nowPlayingLyrics = []
            nowPlayingLyricsSongID = nil
            nowPlayingSession.clear()
            persistence.clear()
        }
    }

    func addToPlaybackQueue(_ song: Song) {
        cancelAutoMixPreparation()
        playbackQueue.append(song)
        persistSnapshot()
        prepareAutoMixIfNeeded()
    }

    func playNext(_ song: Song) async {
        guard currentSong != nil, !queue.isEmpty else {
            await play(song)
            return
        }

        cancelAutoMixPreparation()
        playbackQueue.insertNext(song)
        persistSnapshot()
        prepareAutoMixIfNeeded()
    }

    func moveUpcomingQueueItems(
        fromOffsets source: IndexSet,
        toOffset destination: Int
    ) {
        cancelAutoMixPreparation()
        playbackQueue.moveUpcomingSongs(
            fromOffsets: source,
            toOffset: destination,
            wraps: repeatMode == .all
        )
        persistSnapshot()
        prepareAutoMixIfNeeded()
    }

    private(set) var timelineRate: Double = 0
    private(set) var lyricRevision = 0

    var songLyricOffset: TimeInterval {
        settings.lyricOffset(for: currentSong?.id)
    }

    func transitionDelay(for remaining: TimeInterval) -> TimeInterval? {
        playbackTimelineClock.transitionDelay(for: remaining)
    }

    func playFromLyric(_ timestamp: TimeInterval, in song: Song) async {
        await play(song, in: [song], startAt: settings.lyricSeekTime(timestamp, for: song.id))
    }

    func seekToLyric(_ timestamp: TimeInterval, for id: Int) {
        guard currentSong?.id == id else { return }
        seek(to: settings.lyricSeekTime(timestamp, for: id))
    }

    func seek(to seconds: TimeInterval) {
        let clamped = clampedPlaybackPosition(seconds)
        cancelAutoMixPreparation()
        progress = clamped
        reanchorPlaybackTimeline(to: clamped, rate: 0)
        seekRevision += 1
        engine.seek(to: clamped)
        updateNowPlayingState(
            forceNowPlayingLyrics: true
        )
        persistSnapshot()
    }

    func setNowPlayingLyrics(_ lyrics: [LyricLine], for songID: Int?) {
        guard let songID, currentSong?.id == songID else { return }
        nowPlayingLyricsSongID = songID
        nowPlayingLyrics = lyrics
        lyricRevision &+= 1
        updateNowPlayingLyricMetadata(force: true)
    }

    func applySystemNowPlayingLyricsPreference() {
        updateNowPlayingLyricMetadata(force: true)
    }

    func estimatedProgress(at date: Date = Date()) -> TimeInterval {
        playbackTimelineClock.position(
            at: date,
            duration: playbackDurationLimit
        )
    }

    private var playbackDurationLimit: TimeInterval {
        if duration.isFinite, duration > 0 {
            return duration
        }
        return TimeInterval(currentSong?.durationMS ?? 0) / 1_000
    }

    private func clampedPlaybackPosition(
        _ position: TimeInterval
    ) -> TimeInterval {
        let normalized = position.isFinite
            ? max(position, 0)
            : 0
        let maximum = playbackDurationLimit
        guard maximum.isFinite, maximum > 0 else {
            return normalized
        }
        return min(normalized, maximum)
    }

    private func reanchorPlaybackTimeline(
        to position: TimeInterval,
        rate: Double,
        at date: Date = Date()
    ) {
        playbackTimelineClock.reanchor(
            to: position,
            rate: rate,
            at: date
        )
        timelineRate = playbackTimelineClock.playbackRate
    }

    func beatDebugSnapshot(
        at date: Date = Date()
    ) -> PlaybackBeatDebugSnapshot? {
        currentBeatTimeline?.debugSnapshot(
            at: estimatedProgress(at: date)
        )
    }

    func clearCurrentSongBeatAnalysis() {
        resetBeatAnalysis()
    }

    func clearPlaybackAnalysisCache() async {
        cancelAutoMixPreparation()
        resetBeatAnalysis()
        await beatAnalyzer.clearCache()
        scheduleBeatAnalysisIfNeeded()
        prepareAutoMixIfNeeded()
    }

    @discardableResult
    func analyzeCurrentSongBeats() async -> PlaybackBeatTimeline? {
        guard let song = currentSong,
              let source = currentPlaybackSource,
              source.doPURL == nil else {
            currentBeatTimeline = nil
            beatAnalysisStatus = .idle
            return nil
        }
        if let currentBeatTimeline {
            return currentBeatTimeline
        }
        if case .analyzing = beatAnalysisStatus {
            return nil
        }

        beatAnalysisGeneration += 1
        let generation = beatAnalysisGeneration
        let songID = song.id
        beatAnalysisStatus = .analyzing
        let request = AutoMixAnalysisRequest(
            songID: songID,
            source: source,
            duration: max(
                duration,
                TimeInterval(song.durationMS) / 1_000
            )
        )

        do {
            let analysis = try await beatAnalyzer.analyzeFullTrack(
                request
            )
            try Task.checkCancellation()
            guard generation == beatAnalysisGeneration,
                  currentSong?.id == songID,
                  currentPlaybackSource == source else {
                return nil
            }
            guard let timeline = PlaybackBeatTimeline(
                analysis: analysis
            ) else {
                throw AutoMixAnalysisError
                    .invalidModelOutput
            }
            currentBeatTimeline = timeline
            beatAnalysisStatus = .ready(
                bpm: timeline.bpm,
                confidence: timeline.confidence
            )
            return timeline
        } catch is CancellationError {
            guard generation == beatAnalysisGeneration else {
                return nil
            }
            restoreBeatAnalysisStatus()
            return nil
        } catch {
            guard generation == beatAnalysisGeneration,
                  currentSong?.id == songID,
                  currentPlaybackSource == source else {
                return nil
            }
            beatAnalysisStatus = .failed(
                message: error.localizedDescription
            )
            Self.beatAnalysisLogger.error(
                "Beat analysis failed for song \(songID, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
            return nil
        }
    }

    private func resetBeatAnalysis() {
        beatAnalysisTask?.cancel()
        beatAnalysisTask = nil
        beatAnalysisGeneration += 1
        currentBeatTimeline = nil
        beatAnalysisStatus = .idle
    }

    private func scheduleBeatAnalysisIfNeeded() {
        guard settings.playerBackgroundStyle
            == .flowingLight,
            settings
                .playerBackgroundBeatEffectsEnabled,
            currentSong != nil,
            currentPlaybackSource?.doPURL == nil,
            currentBeatTimeline == nil else {
            return
        }
        if case .analyzing = beatAnalysisStatus {
            return
        }

        beatAnalysisTask?.cancel()
        beatAnalysisTask = Task {
            [weak self] in
            await self?.analyzeCurrentSongBeats()
        }
    }

    private func restoreBeatAnalysisStatus() {
        if let currentBeatTimeline {
            beatAnalysisStatus = .ready(
                bpm: currentBeatTimeline.bpm,
                confidence:
                    currentBeatTimeline.confidence
            )
        } else {
            beatAnalysisStatus = .idle
        }
    }

    func setVolume(_ value: Double) {
        volume = min(max(value, 0), 1)
        applyVolumeControlMode()
        persistSnapshot()
    }

    func applyVolumeControlMode() {
        let effectiveVolume = settings.playerVolumeControlMode == .independent
            ? volume
            : 1
        engine.setVolume(effectiveVolume)
    }

    func applyEqualizerSettings() {
        engine.setEqualizerConfiguration(settings.equalizer.configuration)
    }

    func cycleRepeatMode() {
        cancelAutoMixPreparation()
        switch repeatMode {
        case .off:
            repeatMode = .all
            queueModeIndicator = .repeatAll
        case .all:
            repeatMode = .one
            queueModeIndicator = .repeatOne
        case .one:
            repeatMode = .off
            updateQueueModeIndicator()
        }
        persistSnapshot()
    }


    func toggleShuffle() {
        applyShuffleOrder(isShuffled ? nil : Self.shuffledIndices(queue, startingAt: currentIndex))
    }

    private func applyShuffleOrder(_ order: [Int]?) {
        cancelAutoMixPreparation()
        playbackQueue.setShuffleOrder(order)
        updateQueueModeIndicator(preferred: .shuffle)
        persistSnapshot()
        prepareAutoMixIfNeeded()
    }


    func toggleAutoplay() {
        isAutoplayEnabled.toggle()
        updateQueueModeIndicator(preferred: .autoplay)
        persistSnapshot()
    }

    func toggleAutoMix() {
        setAutoMixEnabled(!isAutoMixEnabled)
    }

    func setAutoMixEnabled(_ isEnabled: Bool) {
        guard isAutoMixEnabled != isEnabled else { return }
        isAutoMixEnabled = isEnabled
        if isEnabled {
            queueModeIndicator = .autoMix
        } else {
            updateQueueModeIndicator()
            cancelAutoMixPreparation()
        }
        persistSnapshot()
        if isEnabled {
            prepareAutoMixIfNeeded()
        }
    }


    func resetAutoMixPreference() {
        setAutoMixEnabled(false)
    }

    func applyAutoMixSettings() {
        cancelAutoMixPreparation()
        persistSnapshot()
        guard isAutoMixEnabled else { return }
        prepareAutoMixIfNeeded()
    }

    private func loadCurrentSong(
        autoplay: Bool,
        startAt: TimeInterval = 0
    ) async {
        guard let song = playbackQueue.currentSong else { return }
        let formerSongID = currentSong?.id
        if song.id != formerSongID {
            playbackRecoveryAttempts = 0
        }
        cancelAutoMixPreparation()
        loadGeneration += 1
        let generation = loadGeneration
        currentLoadShouldAutoplay = autoplay
        isResolvingSource = true
        isLoading = true
        // Unloading can publish the outgoing deck's final clock sample.
        // Finish those callbacks before initializing the incoming song's timeline.
        engine.unload()
        currentSong = song
        resetBeatAnalysis()
        duration = TimeInterval(song.durationMS) / 1_000
        let playbackStartPosition = clampedPlaybackPosition(startAt)
        progress = playbackStartPosition
        reanchorPlaybackTimeline(
            to: playbackStartPosition,
            rate: 0
        )
        isPlaying = false
        currentPlaybackSource = nil
        currentAudioInfo = nil
        playbackIssue = nil
        if nowPlayingLyricsSongID != song.id {
            nowPlayingLyricsSongID = nil
            nowPlayingLyrics = []
            publishedNowPlayingLyricID = nil
        }
        nowPlayingSession.setSong(
            song,
            duration: duration,
            queueIndex: currentIndex,
            queueCount: queue.count,
            lyricsDisplaySettings: nowPlayingLyricsDisplaySettings
        )
        updateNowPlayingState()
        persistSnapshot()

        // A restored remote queue stays paused without fetching an entire file on launch.
        if !autoplay, let track = library.network.track(for: song.id) {
            currentAudioInfo = track.info
            isResolvingSource = false
            isLoading = false
            return
        }
        do {
            let source = try await localMusic.source(
                for: song.id,
                doPEnabled: settings.doPOutputEnabled
            )
            guard generation == loadGeneration, currentSong?.id == song.id else { return }
            let audioInfo = try? await localMusic.audioInfo(for: song.id)
            guard generation == loadGeneration, currentSong?.id == song.id else { return }
            if let updated = library.network.track(for: song.id)?.song {
                playbackQueue.updateMetadata(updated)
                currentSong = updated
                duration = Double(updated.durationMS) / 1_000
                nowPlayingSession.setSong(updated, duration: duration, queueIndex: currentIndex,
                                         queueCount: queue.count, lyricsDisplaySettings: nowPlayingLyricsDisplaySettings)
            }
            currentAudioInfo = audioInfo
            isResolvingSource = false
            let playbackSource = source.withDoPEnabled(settings.doPOutputEnabled)
            currentPlaybackSource = playbackSource
            let shouldAutoplay = currentLoadShouldAutoplay
            let resolvedStartPosition = estimatedProgress()
            await engine.load(
                playbackSource,
                startAt: resolvedStartPosition,
                autoplay: shouldAutoplay
            )
        } catch is CancellationError {
            return
        } catch {
            guard generation == loadGeneration, currentSong?.id == song.id else { return }
            isResolvingSource = false
            isLoading = false
            isPlaying = false
            playbackIssue = PlaybackIssue(song: song, error: error)
            updateNowPlayingState()
            persistSnapshot()
        }
    }

    private func handlePlaybackEnded() async {
        if repeatMode == .one {
            hasRecordedCurrentStart = false
            seek(to: 0)
            engine.play()
            return
        }
        await next()
    }

    private func handleEngineFailure(_ error: Error) async {
        if isResolvingSource {
            return
        }

        if let playbackError = error as? AudioPlaybackError,
           case .itemFailed = playbackError,
           playbackRecoveryAttempts < 2,
           currentSong != nil {
            playbackRecoveryAttempts += 1
            let resumePosition = estimatedProgress()
            let shouldAutoplay = currentLoadShouldAutoplay
            await loadCurrentSong(
                autoplay: shouldAutoplay,
                startAt: resumePosition
            )
            return
        }

        if let song = currentSong {
            playbackIssue = PlaybackIssue(song: song, error: error)
        }
        isLoading = false
        isPlaying = false
        updateNowPlayingState()

        if let playbackError = error as? AudioPlaybackError,
           case .itemFailed = playbackError {
            engine.unload()
        }
        persistSnapshot()
    }

    private func stopAtQueueEnd() {
        cancelAutoMixPreparation()
        engine.pause()
        engine.seek(to: 0)
        progress = 0
        reanchorPlaybackTimeline(to: 0, rate: 0)
        seekRevision += 1
        isPlaying = false
        isLoading = false
        currentLoadShouldAutoplay = false
        updateNowPlayingState()
        persistSnapshot()
    }

    private func bindEngine() {
        settings.airPlayLyricsLatency = engine.airPlayOutputLatency
        engine.onOutputRouteChanged = { [weak self] in
            guard let self else { return }
            self.settings.airPlayLyricsLatency = self.engine.airPlayOutputLatency
        }
        engine.onStateChanged = { [weak self] state in
            guard let self else { return }
            switch state {
            case .idle:
                self.isPlaying = false
                if !self.isResolvingSource {
                    self.isLoading = false
                }
            case .loading:
                self.isPlaying = false
                self.isLoading = true
            case .paused:
                self.isPlaying = false
                if self.engine.expectsPlaybackToContinue {
                    self.isLoading = true
                    self.currentLoadShouldAutoplay = true
                } else {
                    self.isLoading = false
                }
            case .playing:
                self.isPlaying = true
                self.isLoading = false
                self.currentLoadShouldAutoplay = true
                self.playbackRecoveryAttempts = 0
                self.playbackIssue = nil
                self.recordCurrentPlaybackStartIfNeeded()
                self.scheduleBeatAnalysisIfNeeded()
                self.prepareAutoMixIfNeeded()
            }
            self.updateNowPlayingState()
        }
        engine.onPlaybackClockChanged = { [weak self] sample in
            self?.handlePlaybackClockSample(sample)
        }
        engine.onDurationChanged = { [weak self] value in
            guard let self else { return }
            self.duration = value
            self.updateNowPlayingState()
        }
        engine.onPlaybackEnded = { [weak self] in
            let generation = self?.loadGeneration
            Task { @MainActor in
                guard self?.loadGeneration == generation else { return }
                await self?.handlePlaybackEnded()
            }
        }
        engine.onFailure = { [weak self] error in
            let generation = self?.loadGeneration
            Task { @MainActor in
                guard self?.loadGeneration == generation else { return }
                await self?.handleEngineFailure(error)
            }
        }
        engine.onInterruptionBegan = { [weak self] event in
            self?.handleAudioInterruptionBegan(event)
        }
        engine.onInterruptionEnded = { [weak self] shouldResume in
            self?.handleAudioInterruptionEnded(shouldResume: shouldResume)
        }
        engine.onOutputDeviceDisconnected = { [weak self] in
            self?.shouldResumeAfterInterruption = false
        }
    }

    func applyBackgroundAudioMixPolicy() {
        AudioPlaybackSessionConfigurator.preferredMixMode =
            settings.alwaysMixesWithOtherApps
            ? .mixWithOthers
            : .exclusive
        let shouldContinue =
            isPlaying || engine.expectsPlaybackToContinue
        if engine.hasCurrentItem, shouldContinue {
            engine.resumeInPlace()
        }
        updateNowPlayingState()
    }

    private func handleAudioInterruptionBegan(
        _ event: AudioSessionInterruptionBegan
    ) {
        if AudioPlaybackSessionConfigurator.isApplyingConfiguration,
           !event.routeDisconnected {
            return
        }
        shouldResumeAfterInterruption =
            !event.routeDisconnected && isPlaying
        engine.pause()
    }

    private func handleAudioInterruptionEnded(shouldResume: Bool) {
        if shouldResume, shouldResumeAfterInterruption {
            engine.play()
        }
        shouldResumeAfterInterruption = false
    }

    private func handlePlaybackClockSample(
        _ sample: AudioPlaybackClockSample
    ) {
        guard !isResolvingSource else { return }
        let measuredProgress = clampedPlaybackPosition(
            sample.position
        )
        progress = measuredProgress
        if sample.origin == .periodic {
            playbackTimelineClock.synchronizePeriodic(
                to: measuredProgress,
                rate: sample.rate,
                at: sample.sampledAt,
                duration: playbackDurationLimit
            )
            if timelineRate != playbackTimelineClock.playbackRate {
                timelineRate = playbackTimelineClock.playbackRate
            }
        } else {
            reanchorPlaybackTimeline(
                to: measuredProgress,
                rate: sample.rate,
                at: sample.sampledAt
            )
        }
        updateNowPlayingLyricMetadata()
        let second = Int(measuredProgress)
        if second != lastPersistedSecond {
            lastPersistedSecond = second
            persistSnapshot()
        }
        prepareAutoMixIfNeeded()
    }

    private func bindAutoMixCoordinator() {
        autoMixCoordinator.onTransitionBegan = {
            [weak self] context, plan in
            guard let self,
                  context.outgoingSongID
                    == self.currentSong?.id else {
                return
            }
            self.autoMixTransitionKind = plan.kind
            self.autoMixIncomingSongName =
                context.incomingSong.name
            self.autoMixTransitionProgress = 0
        }
        autoMixCoordinator.onTransitionProgress = {
            [weak self] progress in
            guard let self,
                  self.autoMixTransitionProgress != nil else {
                return
            }
            self.autoMixTransitionProgress = progress
        }
        autoMixCoordinator.onTransitionCompleted = {
            [weak self] context in
            self?.completeAutoMixTransition(
                context: context
            )
        }
    }

    private func bindRemoteCommands() {
        nowPlayingSession.onPlay = { [weak self] in
            guard let self else { return }
            if self.engine.hasCurrentItem || self.isLoading {
                self.setLocalPlaybackIntent(true)
            } else {
                Task { @MainActor in await self.retry() }
            }
        }
        nowPlayingSession.onPause = { [weak self] in
            self?.setLocalPlaybackIntent(false)
        }
        nowPlayingSession.onNext = { [weak self] in
            Task { @MainActor in await self?.next() }
        }
        nowPlayingSession.onPrevious = { [weak self] in
            Task { @MainActor in await self?.previous() }
        }
        nowPlayingSession.onSeek = { [weak self] position in
            self?.seek(to: position)
        }
    }

    private func updateNowPlayingState(
        forceNowPlayingLyrics: Bool = false
    ) {
        updateNowPlayingLyricMetadata(
            force: forceNowPlayingLyrics
        )
        nowPlayingSession.updatePlayback(
            position: progress,
            duration: duration,
            isPlaying: isPlaying
        )
    }

    private func updateNowPlayingLyricMetadata(
        force: Bool = false
    ) {
        guard let song = currentSong else { return }
        let lyrics = currentSongLyrics
        let advanceTime = settings.effectiveLyricsAdvanceTime(
            for: lyrics
        ) + songLyricOffset
        let highlightedLyricID = settings.systemNowPlayingLyricsEnabled
            ? LyricPlaybackTimeline.position(
                at: estimatedProgress() + advanceTime,
                in: lyrics
            ).highlightedLyricID
            : nil
        guard force
                || highlightedLyricID
                    != publishedNowPlayingLyricID else {
            return
        }

        let currentLyric = highlightedLyricID.flatMap { lyricID in
            lyrics.first(where: { $0.id == lyricID })
        }
        publishedNowPlayingLyricID = highlightedLyricID
        nowPlayingSession.updateCurrentLyric(
            currentLyric?.text,
            for: song,
            lyricsDisplaySettings: nowPlayingLyricsDisplaySettings
        )
    }

    private var currentSongLyrics: [LyricLine] {
        guard let songID = currentSong?.id,
              nowPlayingLyricsSongID == songID else {
            return []
        }
        return nowPlayingLyrics
    }

    private var nowPlayingLyricsDisplaySettings:
        NowPlayingLyricsDisplaySettings {
        NowPlayingLyricsDisplaySettings(
            isEnabled: settings.systemNowPlayingLyricsEnabled,
            titleFormat: settings.systemNowPlayingLyricsTitleFormat,
            subtitleFormat: settings.systemNowPlayingLyricsSubtitleFormat
        )
    }


    private func recordCurrentPlaybackStartIfNeeded() {
        guard !hasRecordedCurrentStart, let currentSong else { return }
        hasRecordedCurrentStart = true
        library.recordRecentlyPlayed(currentSong)
    }

    func flushPlaybackSnapshot() { persistSnapshot() }

    private func persistSnapshot() {
        guard !queue.isEmpty else {
            persistence.clear()
            return
        }
        persistence.save(
            PlaybackSnapshot(
                queue: queue,
                currentIndex: currentIndex,
                progress: progress,
                repeatMode: repeatMode.rawValue,
                isShuffled: isShuffled,
                shuffledOrder: playbackQueue.persistedShuffleOrder,
                volume: volume,
                historySourceID: nil,
                heartModeEnabled: nil,
                privateRoamingEnabled: nil,
                autoplayEnabled: isAutoplayEnabled,
                autoMixEnabled: isAutoMixEnabled,
                queueModeIndicator: queueModeIndicator?.rawValue
            )
        )
    }

    private func updateQueueModeIndicator(
        preferred: QueuePlaybackModeIndicator? = nil
    ) {
        if let preferred, isModeActive(preferred) {
            queueModeIndicator = preferred
            return
        }

        if repeatMode == .one {
            queueModeIndicator = .repeatOne
        } else if repeatMode == .all {
            queueModeIndicator = .repeatAll
        } else if isShuffled {
            queueModeIndicator = .shuffle
        } else if isAutoplayEnabled {
            queueModeIndicator = .autoplay
        } else if isAutoMixEnabled {
            queueModeIndicator = .autoMix
        } else {
            queueModeIndicator = nil
        }
    }

    private func isModeActive(
        _ mode: QueuePlaybackModeIndicator
    ) -> Bool {
        switch mode {
        case .shuffle:
            isShuffled
        case .repeatAll:
            repeatMode == .all
        case .repeatOne:
            repeatMode == .one
        case .autoplay:
            isAutoplayEnabled
        case .autoMix:
            isAutoMixEnabled
        }
    }

    private func prepareAutoMixIfNeeded() {
        guard currentPlaybackSource?.doPURL == nil else {
            cancelAutoMixPreparation()
            return
        }
        let nextSong = upcomingQueueIndices.first.flatMap {
            queue.indices.contains($0)
                ? queue[$0]
                : nil
        }
        autoMixCoordinator.prepareIfNeeded(
            isEnabled: isAutoMixEnabled,
            isPlaying: isPlaying,
            repeatsCurrentSong: repeatMode == .one,
            outgoingSong: currentSong,
            outgoingSource: currentPlaybackSource,
            outgoingDuration: duration,
            outgoingProgress: estimatedProgress(),
            incomingSong: nextSong,
            configuration: settings.autoMix.configuration
        )
    }

    private func cancelAutoMixPreparation() {
        autoMixTransitionProgress = nil
        autoMixTransitionKind = nil
        autoMixIncomingSongName = nil
        autoMixCoordinator.cancel()
    }

    private func completeAutoMixTransition(
        context: PreparedAutoMixContext
    ) {
        guard context.outgoingSongID == currentSong?.id else {
            cancelAutoMixPreparation()
            return
        }

        guard playbackQueue.move(
            by: 1,
            wraps: repeatMode == .all
        ),
              playbackQueue.currentSong?.id
                == context.incomingSong.id else {
            cancelAutoMixPreparation()
            return
        }

        loadGeneration += 1
        let generation = loadGeneration
        let incoming = library.network.track(for: context.incomingSong.id)?.song ?? context.incomingSong
        if incoming != context.incomingSong { playbackQueue.updateMetadata(incoming) }
        currentSong = incoming
        currentAudioInfo = nil
        resetBeatAnalysis()
        currentPlaybackSource = context.source
        currentLoadShouldAutoplay = true
        isResolvingSource = false
        isLoading = engine.state == .loading
        isPlaying = engine.state == .playing
        playbackIssue = nil
        hasRecordedCurrentStart = false
        lastPersistedSecond = Int(progress)
        nowPlayingLyricsSongID = nil
        nowPlayingLyrics = []
        publishedNowPlayingLyricID = nil

        autoMixTransitionProgress = nil
        autoMixTransitionKind = nil
        autoMixIncomingSongName = nil

        nowPlayingSession.setSong(
            incoming,
            duration: duration,
            queueIndex: currentIndex,
            queueCount: queue.count,
            lyricsDisplaySettings:
                nowPlayingLyricsDisplaySettings
        )
        if isPlaying {
            recordCurrentPlaybackStartIfNeeded()
        }
        updateNowPlayingState(
            forceNowPlayingLyrics: true
        )
        persistSnapshot()
        scheduleBeatAnalysisIfNeeded()
        prepareAutoMixIfNeeded()
        let incomingSongID = context.incomingSong.id
        Task { [weak self] in
            guard let self else { return }
            let audioInfo = try? await self.localMusic.audioInfo(for: incomingSongID)
            guard self.loadGeneration == generation,
                  self.currentSong?.id == incomingSongID else { return }
            self.currentAudioInfo = audioInfo
        }
    }

}
