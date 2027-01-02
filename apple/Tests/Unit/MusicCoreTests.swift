import AVFoundation
import CoreML
import CryptoKit
import Foundation
import XCTest
@testable import YuBing

final class MusicCoreTests: XCTestCase {
    func testPhoneRecentsKeepOrderAcrossSourcesAndSkipMissingOrDuplicateIDs() throws {
        let remote = -9_007_199_254_740_995
        let library = (Array(1...50) + [remote]).map { Song(id: $0, name: String($0), artists: []) }
        let history = [remote, 100, remote, 49, 49] + Array(1...50)
        let recent = PhoneWatchSyncService.resolveRecent(history, from: library)
        XCTAssertEqual(recent.map(\.id), [remote, 49] + Array(1...28))
        XCTAssertTrue(PhoneWatchSyncService.resolveRecent([], from: library).isEmpty)
        let tracks = recent.map {
            WatchRecentTrack(id: Int64($0.id), title: $0.name, artist: "Artist",
                             artwork: Data(repeating: UInt8(truncatingIfNeeded: $0.id), count: 1_400))
        }
        let data = try WatchRecentTrack.encodePreview(tracks)
        XCTAssertLessThanOrEqual(data.count, 56 * 1024)
        XCTAssertEqual(try PropertyListDecoder().decode([WatchRecentTrack].self, from: data), tracks)
    }

    func testWatchRecentPreviewBoundsOversizedMetadataAndAllowsClearingHistory() throws {
        let tracks = (1...35).map {
            WatchRecentTrack(id: Int64($0), title: String(repeating: "🎵", count: 700), artist: "歌手",
                             artwork: Data(repeating: UInt8($0), count: 3_000))
        }
        let data = try WatchRecentTrack.encodePreview(tracks)
        XCTAssertLessThanOrEqual(data.count, 56 * 1024)
        let preview = try PropertyListDecoder().decode([WatchRecentTrack].self, from: data)
        XCTAssertEqual(preview.map(\.id), tracks.prefix(30).map(\.id))
        let empty = try WatchRecentTrack.encodePreview([])
        XCTAssertEqual(try PropertyListDecoder().decode([WatchRecentTrack].self, from: empty), [])
    }

    @MainActor
    func testWatchExportsCalibratedLyricsAndRetainsTranslationAndHarmony() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        let player = PlayerStore(settings: settings, library: LibraryStore(defaults: defaults))
        let id = -9_007_199_254_740_995
        settings.setLyricOffsetMS(350, for: id)
        let word = LyricSyllable(text: "a", startTime: 2, endTime: 5)
        let vocal = LyricBackgroundVocal(time: 2, duration: 3, text: "a", syllables: [word],
                                         translation: "和声", position: .beforePrimary)
        let line = LyricLine(time: 2, duration: 3, text: "啊", syllables: [word], romanization: "a",
                             romanizationSyllables: [word], translation: "译文", backgroundVocal: vocal)
        let value = player.watchLyric(line, for: id)
        XCTAssertEqual(value.time, 1.65, accuracy: 0.00001)
        XCTAssertEqual(value.duration, 3)
        XCTAssertEqual(value.translation, "译文")
        XCTAssertEqual(value.romanization, "a")
        XCTAssertEqual(value.words, value.romanizedWords)
        XCTAssertEqual(try XCTUnwrap(value.words?.first?.end), 4.65, accuracy: 0.00001)
        XCTAssertEqual(value.background?.words, value.words)
        XCTAssertEqual(value.background?.before, true)
        XCTAssertEqual(value.background?.time, value.time)
        XCTAssertEqual(player.watchLyric(LyricLine(time: 0.1, text: "a"), for: id).time, 0)
        let item = WatchOfflineTrack(track: WatchMusicTrack(id: Int64(id), title: "A", artist: "B"), lyrics: [value])
        let decoded = try JSONDecoder().decode(WatchOfflineTrack.self, from: JSONEncoder().encode(item))
        XCTAssertEqual(decoded, item)
    }

    func testWatchFavoriteChangesSurviveStaleCatalogAndRelaunch() throws {
        var pending = WatchFavoriteChanges()
        let first = UUID(), second = UUID()
        pending.record(-42, enabled: true, token: first)
        pending.record(7, enabled: false, token: second)
        let data = try JSONEncoder().encode(pending)
        pending = try JSONDecoder().decode(WatchFavoriteChanges.self, from: data)
        var stale = WatchCatalog(playlists: [.init(id: 0, name: "", tracks: [7])], favoriteReceipt: first)
        pending.reconcile(&stale)
        pending.reconcile(&stale)
        XCTAssertEqual(stale.playlists.first?.tracks, [-42])
        stale.favoriteReceipt = second
        pending.reconcile(&stale)
        XCTAssertTrue(pending.values.isEmpty)
        var newer = WatchCatalog()
        pending.reconcile(&newer)
        XCTAssertTrue(newer.playlists.isEmpty)
    }

    func testWatchOnlyAcceptsLibraryCommands() throws {
        for action in ["play", "playFromQueue", "toggle", "next", "previous", "seek", "mode"] {
            let data = try JSONSerialization.data(withJSONObject: ["action": action, "trackIDs": []] as [String: Any])
            XCTAssertThrowsError(try JSONDecoder().decode(WatchMusicCommand.self, from: data))
        }
        let data = try JSONEncoder().encode(WatchMusicCommand(action: .syncOffline, trackIDs: [42]))
        XCTAssertEqual(try JSONDecoder().decode(WatchMusicCommand.self, from: data).trackIDs, [42])
    }

    func testWatchCanReopenOlderDownloads() throws {
        let legacy = Data(#"{"track":{"id":-9007199254740995,"title":"A","artist":"B"},"lyrics":[{"id":"1","time":1.5,"text":"a"}]}"#.utf8)
        let item = try JSONDecoder().decode(WatchOfflineTrack.self, from: legacy)
        XCTAssertEqual(item.audioName, "-9007199254740995.m4a")
        XCTAssertEqual(item.lyrics.first?.time, 1.5)
    }

    func testWatchKeepsOriginalPCMAndConvertsUnsupportedContainerToAAC() async throws {
        let original = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: original) }
        do {
            let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
            let silence = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100))
            silence.frameLength = 44_100
            for channel in 0..<2 { silence.floatChannelData?[channel].update(repeating: 0, count: 44_100) }
            let file = try AVAudioFile(forWriting: original, settings: format.settings)
            try file.write(from: silence)
        }
        let (pcm, quality) = try await PhoneWatchSyncService.prepareAudio(PlaybackSource(url: original, bitrate: nil, format: "wav"))
        defer { try? FileManager.default.removeItem(at: pcm) }
        XCTAssertEqual(pcm.pathExtension, "wav")
        XCTAssertNotEqual(quality, "high")
        XCTAssertEqual(try Data(contentsOf: pcm), try Data(contentsOf: original))
        // A decoded cache can itself be lossless even if the user's original container wasn't supported.
        let (aac, fallbackQuality) = try await PhoneWatchSyncService.prepareAudio(PlaybackSource(url: original, bitrate: nil, format: "ogg"))
        defer { try? FileManager.default.removeItem(at: aac) }
        XCTAssertEqual(aac.pathExtension, "m4a")
        XCTAssertEqual(fallbackQuality, "high")
        let format = try AVAudioFile(forReading: aac).fileFormat
        XCTAssertEqual(format.streamDescription.pointee.mFormatID, kAudioFormatMPEG4AAC)
    }

    func testHiResBadgeRequiresLosslessAudioAndKeepsFractionalRates() throws {
        let cdQuality = LocalAudioInfo(
            sampleRate: 44_100,
            bitDepth: 16,
            bitrate: 900_000,
            isDSD: false,
            isLossless: true
        )
        XCTAssertFalse(cdQuality.isHiRes)
        XCTAssertEqual(TrackAudioDetails(format: "flac", info: cdQuality).quality, .sq)
        XCTAssertEqual(TrackAudioDetails(format: "m4a", info: cdQuality).quality, .sq)

        let highResolution = LocalAudioInfo(
            sampleRate: 88_200,
            bitDepth: 24,
            bitrate: 2_000_000,
            isDSD: false,
            isLossless: true
        )
        XCTAssertTrue(highResolution.isHiRes)
        XCTAssertEqual(TrackAudioDetails(format: "flac", info: highResolution).quality, .hr)
        XCTAssertEqual(highResolution.specificationText, "24-bit · 88.2 kHz")

        let compressedUpsample = LocalAudioInfo(
            sampleRate: 96_000,
            bitDepth: 24,
            bitrate: 320_000,
            isDSD: false,
            isLossless: false
        )
        XCTAssertFalse(compressedUpsample.isHiRes)
        XCTAssertEqual(TrackAudioDetails(format: "m4a", info: compressedUpsample).quality, .hq)
        XCTAssertEqual(TrackAudioDetails(format: "wav", info: compressedUpsample).quality, .hq)
        XCTAssertEqual(TrackAudioDetails(format: "MP3", info: nil).quality, .hq)
        XCTAssertEqual(TrackAudioDetails(format: "FLAC", info: nil).quality, .sq)
        XCTAssertEqual(TrackAudioDetails(format: "dsf", info: nil).quality, .hr)
        XCTAssertNil(TrackAudioDetails(format: "m4a", info: nil).quality)
        XCTAssertNil(TrackAudioDetails(format: "ogg", info: nil).quality)

        let legacy = Data(
            #"{"sampleRate":96000,"bitDepth":24,"bitrate":3000000,"isDSD":false}"#.utf8
        )
        let decoded = try JSONDecoder().decode(LocalAudioInfo.self, from: legacy)
        XCTAssertNil(decoded.isLossless)
        XCTAssertFalse(decoded.isHiRes)
    }

    func testEmbeddedLRCSeparatesPairedEnglishAndChineseLyrics() throws {
        let lyrics = """
        [ti:Example Song]
        [00:00.00]First original line
        [00:00.00]第一句翻译
        [00:02.40]Second original line
        [00:02.40]第二句翻译
        [00:04.80]Third original line
        [00:04.80]第三句翻译
        [00:07.20]Fourth original line
        [00:07.20]第四句翻译
        """
        let resolved = try LocalLyricsDocument(embedded: lyrics).resolve()
        XCTAssertEqual(resolved.lines.map(\.text), [
            "First original line",
            "Second original line",
            "Third original line",
            "Fourth original line",
        ])
        XCTAssertEqual(
            resolved.lines.compactMap(\.translation),
            ["第一句翻译", "第二句翻译", "第三句翻译", "第四句翻译"]
        )
    }

    func testInlineTranslationDetectionKeepsSameLanguageHarmony() throws {
        let lyrics = """
        [00:00.00]First original line
        [00:00.00]第一句翻译
        [00:02.00]Second original line
        [00:02.00]Second harmony line
        [00:02.00]第二句翻译
        [00:04.00]Third original line
        [00:04.00]第三句翻译
        [00:06.00]Fourth original line
        [00:06.00]第四句翻译
        """
        let resolved = try LocalLyricsDocument(embedded: lyrics).resolve()
        XCTAssertTrue(resolved.lines.contains { $0.text == "Second harmony line" })
        XCTAssertEqual(
            resolved.lines.first { $0.text == "Second original line" }?.translation,
            "第二句翻译"
        )
    }

    func testInlineTranslationDetectionDoesNotTreatJapaneseAsChinese() throws {
        let lyrics = """
        [00:00.00]First original line
        [00:00.00]最初の歌詞
        [00:02.00]Second original line
        [00:02.00]二番目の歌詞
        [00:04.00]Third original line
        [00:04.00]三番目の歌詞
        """
        let resolved = try LocalLyricsDocument(embedded: lyrics).resolve()
        XCTAssertEqual(resolved.lines.count, 6)
        XCTAssertTrue(resolved.lines.allSatisfy { $0.translation == nil })
    }

    func testInlineTranslationsLeaveUnpairedLyricsAndMetadataIntact() throws {
        let lyrics = """
        [ar:Example Artist]
        [offset:350]
        [00:00.00]Unpaired opening
        [00:02.00]First original line
        [00:02.00]第一句翻译
        [00:04.00]
        [00:06.00]Second original line
        [00:06.00]第二句翻译
        [00:08.00]Unpaired ending
        [00:10.00]Third original line
        [00:10.00]第三句翻译
        """
        let resolved = try LocalLyricsDocument(embedded: lyrics).resolve()
        XCTAssertEqual(
            resolved.lines.map(\.text),
            ["Unpaired opening", "First original line", "Second original line",
             "Unpaired ending", "Third original line"]
        )
        XCTAssertEqual(resolved.lines.first?.time ?? -1, 0, accuracy: 0.001)
        XCTAssertNil(resolved.lines.first?.translation)
        XCTAssertEqual(resolved.lines.first { $0.text == "First original line" }?.time ?? -1,
                       1.65, accuracy: 0.001)
        XCTAssertEqual(resolved.lines.first { $0.text == "Second original line" }?.translation,
                       "第二句翻译")
        XCTAssertEqual(resolved.lines.first { $0.text == "Second original line" }?.time ?? -1,
                       5.65, accuracy: 0.001)
    }

    func testSeparateTranslationOverridesInlineTranslationAndUsesOffset() throws {
        let lyrics = """
        [offset:1000]
        [00:00.00]First original line
        [00:00.00]内嵌翻译一
        [00:02.00]Second original line
        [00:02.00]内嵌翻译二
        [00:04.00]Third original line
        [00:04.00]内嵌翻译三
        """
        let separate = """
        [offset:1000]
        [00:00.00]外置翻译一
        [00:02.00]外置翻译二
        [00:04.00]外置翻译三
        """
        let resolved = try LocalLyricsDocument(
            embedded: lyrics,
            translation: separate
        ).resolve()
        XCTAssertEqual(resolved.lines.first?.time, 0)
        XCTAssertEqual(resolved.lines.first?.translation, "外置翻译一")
    }

    @MainActor
    func testCoverFlowHapticsFollowDraggedAlbumAndLandingOnly() {
        let first = CoverFlowSelection(albumID: 1, isDragging: false)
        let draggingFirst = CoverFlowSelection(albumID: 1, isDragging: true)
        let draggingSecond = CoverFlowSelection(albumID: 2, isDragging: true)
        let second = CoverFlowSelection(albumID: 2, isDragging: false)
        XCTAssertFalse(draggingFirst.shouldPlayFeedback(after: first))
        XCTAssertTrue(draggingSecond.shouldPlayFeedback(after: draggingFirst))
        XCTAssertTrue(draggingFirst.shouldPlayFeedback(after: draggingSecond))
        XCTAssertFalse(second.shouldPlayFeedback(after: draggingSecond))
        XCTAssertTrue(second.shouldPlayFeedback(after: draggingFirst))
        XCTAssertFalse(second.shouldPlayFeedback(after: first))
    }

    @MainActor
    func testCoverFlowRowsPreserveEveryAlbumInBothOrientations() {
        let albums = (0..<7).map { Album(id: $0, name: "Album \($0)") }
        XCTAssertEqual(HomeView.shelves(albums, tablet: false), [albums])
        let rows = HomeView.shelves(albums, tablet: true)
        XCTAssertEqual(rows.map(\.count), [4, 3])
        XCTAssertEqual(rows.flatMap { $0 }, albums)
        XCTAssertEqual(HomeView.shelves([albums[0]], tablet: true), [[albums[0]]])
        XCTAssertTrue(HomeView.shelves([], tablet: true).isEmpty)
    }

    @MainActor
    func testPlayingTracksResolveToTheirShelfEvenWithoutAlbumTags() {
        let songs = [
            Song(id: 11, name: "A", artists: [], album: Album(id: 101, name: "Live")),
            Song(id: 12, name: "B", artists: [], album: Album(id: 102, name: "Live")),
            Song(id: 13, name: "C", artists: [], album: Album(id: 103, name: "")),
            Song(id: 14, name: "D", artists: [])
        ]
        let albums = LibraryStore.makeAlbums(songs)
        XCTAssertEqual(songs.map(\.shelfAlbumID), [101, 102, 13, 14])
        let rows = HomeView.shelves(albums, tablet: true)
        XCTAssertEqual(rows.map { $0.map(\.id) }, [[101, 102], [13, 14]])
    }

    func testManagedImportCopiesAndLoadsMatchingLyricSidecar() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString)
        let incoming = root.appending(path: "Incoming")
        let libraryRoot = root.appending(path: "Library")
        try FileManager.default.createDirectory(
            at: incoming,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }

        let audio = incoming.appending(path: "Sample.wav")
        try makeWaveFile().write(to: audio)
        try """
        [00:00.00]First line
        [00:01.00]
        [00:02.00]Second line
        """.write(
            to: incoming.appending(path: "Sample.LRC"),
            atomically: true,
            encoding: .utf8
        )

        let library = LocalMusicLibrary(
            root: libraryRoot,
            legacyRoot: incoming
        )
        let id = try await library.importFile(audio)
        let loadedLyrics = try await library.localLyrics(for: id)
        let lyrics = try XCTUnwrap(loadedLyrics)
        XCTAssertEqual(lyrics.lines.map(\.text), ["First line", "Second line"])
        XCTAssertEqual(lyrics.lines.first?.explicitEndTime, 1)

        let manual = incoming.appending(path: "Manual.lrc")
        try "[00:00.500]Override".write(to: manual, atomically: true, encoding: .utf8)
        try await library.importLyrics(manual, for: id)
        let reloaded = try await library.localLyrics(for: id)
        XCTAssertEqual(reloaded?.lines.first?.text, "Override")
        XCTAssertEqual(reloaded?.lines.first?.time, 0.5)

        let managedFolder = libraryRoot.appending(path: String(id))
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: managedFolder.appending(path: "audio.lrc").path
            )
        )
    }

    @MainActor
    func testPrimaryTabsOnInstallUpgradeReorderAndReset() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let primary: [AppTab] = [.home, .library, .search, .settings]
        XCTAssertEqual(AppSettings(defaults: defaults).visibleTabs, primary)

        let previous = ["settings", "home", "library", "libraryHistory"]
        defaults.set(["tabBar": ["order": previous, "visible": previous]], forKey: "yubing.navigation.pageLayout")
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.visibleTabs, [.home, .library, .search, .libraryHistory, .settings])
        settings.setTab(.libraryHistory, visible: false, in: .tabBar)
        settings.setTab(.settings, visible: false, in: .tabBar)
        settings.setTab(.search, visible: false, in: .tabBar)
        XCTAssertEqual(settings.visibleTabs, primary)
        settings.navigationLayout.reorder([.search, .library], in: .tabBar)
        let restored = AppSettings(defaults: defaults)
        XCTAssertEqual(restored.visibleTabs, [.home, .search, .library, .settings])
        restored.resetTabLayout()
        XCTAssertEqual(AppSettings(defaults: defaults).visibleTabs, primary)
    }

    @MainActor
    func testOffsetsArePerSongPersistentAndReversible() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.lyricOffset(for: nil), 0)
        settings.setLyricOffsetMS(300, for: -1)
        XCTAssertEqual(settings.lyricOffset(for: -2), 0)
        settings.setLyricOffsetMS(-200, for: -2)
        let restored = AppSettings(defaults: defaults)
        XCTAssertEqual(restored.lyricSeekTime(59.5, for: -1), 59.2, accuracy: 0.0001)
        XCTAssertEqual(restored.lyricSeekTime(59.5, for: -2), 59.7, accuracy: 0.0001)
        XCTAssertEqual(restored.lyricSeekTime(0.1, for: -1), 0)
        restored.setLyricOffsetMS(0, for: -1)
        XCTAssertEqual(AppSettings(defaults: defaults).lyricOffset(for: -1), 0)
        XCTAssertEqual(restored.lyricOffsetMS(for: -2), -200)
    }

    @MainActor
    func testNowPlayingSubtitleDefaultsToArtistDashTitleAndMigratesOldDefaults() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(AppLanguage.simplifiedChinese.rawValue, forKey: AppLanguage.storageKey)
        defaults.set("{歌名} · {作者}", forKey: "systemNowPlayingLyricsSubtitleFormat")

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.systemNowPlayingLyricsSubtitleFormat, "{歌手} - {歌名}")
        XCTAssertEqual(
            defaults.string(forKey: "systemNowPlayingLyricsSubtitleFormat"),
            "{歌手} - {歌名}"
        )
        let metadata = NowPlayingLyricsFormatter.metadata(
            songTitle: "长城",
            songArtist: "BEYOND",
            currentLyric: "山河在我心",
            settings: NowPlayingLyricsDisplaySettings(
                isEnabled: true,
                titleFormat: "{歌词}",
                subtitleFormat: settings.systemNowPlayingLyricsSubtitleFormat
            )
        )
        XCTAssertEqual(metadata.subtitle, "BEYOND - 长城")
    }

    func testLegacyChineseArtistTokenRemainsUsableInCustomFormat() {
        let metadata = NowPlayingLyricsFormatter.metadata(
            songTitle: "长城",
            songArtist: "BEYOND",
            currentLyric: nil,
            settings: NowPlayingLyricsDisplaySettings(
                isEnabled: true,
                titleFormat: "{歌词}",
                subtitleFormat: "{作者} - {歌名}"
            )
        )
        XCTAssertEqual(metadata.subtitle, "BEYOND - 长城")
    }

    @MainActor
    func testNowPlayingSubtitleKeepsCustomFormat() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(AppLanguage.english.rawValue, forKey: AppLanguage.storageKey)
        defaults.set("{Artist} / {Title}", forKey: "systemNowPlayingLyricsSubtitleFormat")

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.systemNowPlayingLyricsSubtitleFormat, "{Artist} / {Title}")
        let metadata = NowPlayingLyricsFormatter.metadata(
            songTitle: "The Wall",
            songArtist: "BEYOND",
            currentLyric: nil,
            settings: NowPlayingLyricsDisplaySettings(
                isEnabled: true,
                titleFormat: "{Lyrics}",
                subtitleFormat: settings.systemNowPlayingLyricsSubtitleFormat
            )
        )
        XCTAssertEqual(metadata.subtitle, "BEYOND / The Wall")
    }

    func testClockRatePauseSeekAndInterludeHandoff() throws {
        var clock = PlaybackTimelineClock()
        let anchor = Date(timeIntervalSinceReferenceDate: 100)
        clock.reanchor(to: 89.2, rate: 1.5, at: anchor)
        XCTAssertEqual(try XCTUnwrap(clock.transitionDelay(for: 0.3)), 0.2, accuracy: 0.0001)
        XCTAssertEqual(clock.position(at: anchor.addingTimeInterval(0.2), duration: 291), 89.5, accuracy: 0.0001)
        clock.reanchor(to: 59.5, rate: 0, at: anchor)
        XCTAssertNil(clock.transitionDelay(for: 0.3))
        XCTAssertEqual(clock.position(at: anchor.addingTimeInterval(8), duration: 291), 59.5)
        clock.synchronizePeriodic(to: 60.5, rate: 0.75, at: anchor, duration: 291)
        XCTAssertEqual(try XCTUnwrap(clock.transitionDelay(for: 0.3)), 0.4, accuracy: 0.0001)
        let lines = try LocalLyricsDocument(embedded: "[01:20.00]A\n[01:23.50]\n[01:29.50]B").resolve().lines
        let pauses = LyricInterludeTimeline.interludes(from: LyricInterludeTimeline.candidates(in: lines), detectionPolicy: .preciseTiming)
        for time in [89.2, 89.49] {
            XCTAssertNil(LyricPlaybackTimeline.position(at: time, in: lines).highlightedLyricID)
            XCTAssertNotNil(LyricInterludeTimeline.position(at: time, in: pauses).focusedInterludeID)
        }
        XCTAssertNil(LyricInterludeTimeline.position(at: 89.5, in: pauses).focusedInterludeID)
        XCTAssertEqual(LyricPlaybackTimeline.position(at: 89.5, in: lines).highlightedLyricID, lines.last?.id)
    }

    func testBeatNetLoadsFromInstalledApp() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "BeatNetBDA", withExtension: "mlmodelc"))
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly
        let model = try MLModel(contentsOf: url, configuration: config)
        XCTAssertFalse(model.modelDescription.inputDescriptionsByName.isEmpty)
        XCTAssertFalse(model.modelDescription.outputDescriptionsByName.isEmpty)
    }

    func testPositiveAndNegativeLRCOffsetsPreserveWordTiming() throws {
        let advanced = try LocalLyricsDocument(
            embedded: """
            [offset:+250]
            [00:01.00]<00:01.00>Hello <00:02.00>world
            [00:03.00]Next
            """
        ).resolve()

        let first = try XCTUnwrap(advanced.lines.first)
        XCTAssertEqual(first.time, 0.75, accuracy: 0.0001)
        XCTAssertEqual(first.text, "Hello world")
        XCTAssertEqual(first.syllables.map(\.text), ["Hello ", "world"])
        XCTAssertEqual(first.syllables.first?.startTime ?? -1, 0.75, accuracy: 0.0001)
        XCTAssertEqual(first.syllables.last?.startTime ?? -1, 1.75, accuracy: 0.0001)

        let delayed = try LocalLyricsDocument(
            embedded: "[offset:-500]\n[00:02.00]Later"
        ).resolve()
        XCTAssertEqual(delayed.lines.first?.time ?? -1, 2.5, accuracy: 0.0001)
    }

    func testLongInstrumentalGapsInProvidedSongRemainUnhighlighted() throws {
        // Anonymous timestamp fixture based on the user's local FLAC.
        // It preserves the four interlude boundaries without copying lyrics.
        let source = """
        [01:16.000]Verse one
        [01:23.500]
        [01:29.500]Verse two
        [02:20.000]Chorus one
        [02:23.500]
        [02:35.500]Chorus two
        [03:20.000]Bridge
        [03:28.500]
        [03:57.500]Final chorus
        [04:20.000]Outro
        [04:24.500]
        """
        let lines = try LocalLyricsDocument(embedded: source).resolve().lines
        let gaps: [(end: TimeInterval, next: TimeInterval?)] = [
            (83.5, 89.5),
            (143.5, 155.5),
            (208.5, 237.5),
            (264.5, nil),
        ]

        XCTAssertEqual(lines.count, 7)
        for gap in gaps {
            let preceding = try XCTUnwrap(
                lines.last(where: { ($0.explicitEndTime ?? .infinity) == gap.end })
            )
            XCTAssertEqual(
                LyricPlaybackTimeline.position(at: gap.end - 0.01, in: lines)
                    .highlightedLyricID,
                preceding.id,
                "The sung line should remain active until the blank timestamp."
            )

            let pause = LyricPlaybackTimeline.position(at: gap.end, in: lines)
            XCTAssertNil(
                pause.highlightedLyricID,
                "No lyric should be highlighted during the \(gap.end)-second interlude."
            )
            XCTAssertFalse(pause.activeLyricIDs.contains(preceding.id))

            if let nextStart = gap.next {
                XCTAssertEqual(pause.nextTransitionTime ?? -1, nextStart, accuracy: 0.0001)
                let following = try XCTUnwrap(lines.first(where: { $0.time == nextStart }))
                XCTAssertEqual(
                    LyricPlaybackTimeline.position(at: nextStart, in: lines)
                        .highlightedLyricID,
                    following.id
                )
            } else {
                XCTAssertNil(pause.nextTransitionTime)
                XCTAssertNil(
                    LyricPlaybackTimeline.position(at: 291.44, in: lines)
                        .highlightedLyricID
                )
            }
        }
    }

    func testInitialLyricFocusDoesNotReturnDuringTheProvidedSongsOutro() throws {
        let source = """
        [00:59.500]First vocal
        [04:21.500]Last vocal
        [04:24.500]
        """
        let lines = try LocalLyricsDocument(embedded: source).resolve().lines
        let first = try XCTUnwrap(lines.first?.id)

        XCTAssertEqual(
            LyricPlaybackTimeline.initialFocusLyricID(at: 0, in: lines),
            first
        )
        XCTAssertEqual(
            LyricPlaybackTimeline.initialFocusLyricID(
                at: 59.499,
                in: lines
            ),
            first
        )
        XCTAssertNil(
            LyricPlaybackTimeline.initialFocusLyricID(
                at: 59.5,
                in: lines
            )
        )
        XCTAssertNil(
            LyricPlaybackTimeline.initialFocusLyricID(
                at: 264.5,
                in: lines
            )
        )
        XCTAssertNil(
            LyricPlaybackTimeline.initialFocusLyricID(
                at: 291.44,
                in: lines
            )
        )
        XCTAssertNil(
            LyricPlaybackTimeline.initialFocusLyricID(
                at: .nan,
                in: lines
            )
        )
    }

    func testEmbeddedTitleAndMusicEditMarkersDoNotAppearAsLyrics() throws {
        let source = """
        [00:02.500]Same title
        [00:25.500]music
        [00:59.500]Opening lyric
        [01:23.500]
        [01:29.500]Next lyric
        """
        let lines = try LocalLyricsDocument(embedded: source)
            .resolve(metadataTitle: "Same title")
            .lines

        XCTAssertEqual(lines.map(\.text), ["Opening lyric", "Next lyric"])
        XCTAssertEqual(lines.first?.time ?? -1, 59.5, accuracy: 0.0001)
        XCTAssertEqual(
            lines.first?.explicitEndTime ?? -1,
            83.5,
            accuracy: 0.0001
        )

        let unrelatedCue = try LocalLyricsDocument(embedded: source)
            .resolve(metadataTitle: "Different title")
            .lines
        XCTAssertEqual(unrelatedCue.first?.text, "Same title")

        let shortLeadIn = """
        [00:02.500]Same title
        [00:25.500]music
        [00:30.000]Opening lyric
        """
        XCTAssertEqual(
            try LocalLyricsDocument(embedded: shortLeadIn)
                .resolve(metadataTitle: "Same title")
                .lines.first?.text,
            "Same title"
        )
    }

    func testSoloCreditsAndSustainedNotesForEmbeddedAndImportedLRC() throws {
        // Reproduction timestamps from the two local FLACs, with synthetic text.
        let sun = """
        [00:00.00]Title
        [00:06.18]词 Lyrics：One
        [00:12.37]曲 Compose：Two
        [00:18.55]唱
        [00:24.98]下一句
        [00:32.14]啊
        [00:42.62]继续
        """
        let tears = """
        [00:00.00]作词：A
        [00:00.26]作曲：B
        [00:00.52]编曲：C
        [00:00.78]制作人：D
        [00:01.56]录音室/混音室 : One
        [00:02.40]录音师/混音师 : Two
        [00:03.32]
        [00:49.46]起
        [00:53.34]承
        [00:56.79]拉长
        [01:03.41]
        [01:05.01]下句
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".lrc")
        defer { try? FileManager.default.removeItem(at: url) }
        for source in [sun, tears] {
            try source.write(to: url, atomically: true, encoding: .utf8)
            for document in [LocalLyricsDocument(embedded: source), try LocalLyricsDocument(contentsOf: url)] {
                let lines = try document.resolve().lines
                XCTAssertTrue(lines.allSatisfy { $0.agent == nil })
                let pauses = LyricInterludeTimeline.interludes(in: lines, detectionPolicy: .automatic(minimumInferredGapDuration: 4))
                let probes = source == sun ? [42.61, 2, 24.97, 32.14, 42.62] : [54, 63.4, 49.46, 56.8]
                for time in probes {
                    let current = try XCTUnwrap(lines.last { $0.time <= time })
                    XCTAssertEqual(LyricPlaybackTimeline.position(at: time, in: lines).highlightedLyricID, current.id)
                    XCTAssertNil(LyricInterludeTimeline.position(at: time, in: pauses).focusedInterludeID)
                }
                if source == sun {
                    XCTAssertEqual(lines[1].text, "词 Lyrics：One")
                    XCTAssertTrue(pauses.isEmpty)
                } else {
                    XCTAssertEqual(lines[4].text, "录音室/混音室 : One")
                    XCTAssertNotNil(LyricInterludeTimeline.position(at: 40, in: pauses).focusedInterludeID)
                }
            }
        }
    }

    #if DEBUG
    @MainActor
    func testEmbeddedEnhancedLyricsWinOverPlainSidecar() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: root) }

        let source = """
        [00:01.000]They [00:01.500]told [00:02.000]him[00:02.500]
        [00:01.000]他们对他说[00:02.500]
        [00:03.000]Don't [00:03.500]wanna [00:04.000]go[00:04.500]
        [00:03.000]不想离开[00:04.500]
        """
        let audio = root.appending(path: "Beat.flac")
        try SimulatorMusicFixture.writeLyricFixture(
            to: audio,
            seconds: 12,
            lyrics: source
        )
        try "[00:01.000]Sidecar only".write(
            to: root.appending(path: "Beat.lrc"),
            atomically: true,
            encoding: .utf8
        )

        let local = LocalMusicLibrary(
            root: root.appending(path: "Library")
        )
        let id = try await local.importFile(audio)
        let loaded = try await local.localLyrics(for: id)
        let resolved = try XCTUnwrap(loaded)
        XCTAssertEqual(
            resolved.lines.map(\.text),
            ["They told him", "Don't wanna go"]
        )
        XCTAssertEqual(
            resolved.lines.map(\.translation),
            ["他们对他说", "不想离开"]
        )
        XCTAssertTrue(resolved.lines.allSatisfy(\.isSyllableSynced))
    }

    @MainActor
    func testCompleteSoloTimelinesDoNotInsertEarlyInterludes() async throws {
        // Centiseconds only. Negative entries are explicit blank LRC cues.
        let timelines = [
            [0, 618, 1237, 1855, 2498, 3214, 4262, 4754, 5109, 5477, 6028, 6847, 7579, 8363,
             10754, 11396, 12120, 13159, 13653, 14019, 14376, 14939, 15755, 16477, 17271, 18435,
             19116, 19475, 20041, 20844, 21576, 22558],
            [0, 26, 52, 78, 156, 240, -332, 4946, 5334, 5679, -6341, 6501, 6885, 7227, -8020,
             8442, 8823, 9206, -9913, 9987, 10376, 10761, -11446, 11535, 11920, 12265, 12654,
             -13471, 17746, 18129, 18464, -19130, 19290, 19674, 20018, -20788, 21229, 21614,
             21996, -22707, 22779, 23163, 23552, -24235, 24325, 24716, 25095, -25781, 25874,
             26263, 26643, 27378, -27827, 29855, 29975, 30059, 30181]
        ]
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let local = LocalMusicLibrary(root: root.appending(path: "Library"))
        for (index, cues) in timelines.enumerated() {
            let source = cues.map { cue in
                let t = abs(cue)
                return String(format: "[%02d:%02d.%02d]", t / 6000, t / 100 % 60, t % 100)
                    + (cue < 0 ? "" : "Line \(t)")
            }.joined(separator: "\n")
            let audio = root.appending(path: "Solo\(index).flac")
            try SimulatorMusicFixture.writeLyricFixture(to: audio, seconds: index == 0 ? 262 : 313, lyrics: source)
            let id = try await local.importFile(audio)
            let embedded = try await local.localLyrics(for: id)
            try verifyTimeline(try XCTUnwrap(embedded).lines, cues: cues, prefix: "Line")
            let lrc = root.appending(path: "Lyrics\(index).lrc")
            try source.replacingOccurrences(of: "Line ", with: "Imported ").write(to: lrc, atomically: true, encoding: .utf8)
            try await local.importLyrics(lrc, for: id)
            let imported = try await local.localLyrics(for: id)
            try verifyTimeline(try XCTUnwrap(imported).lines, cues: cues, prefix: "Imported")
        }

        func verifyTimeline(_ lines: [LyricLine], cues: [Int], prefix: String) throws {
            XCTAssertEqual(lines.count, cues.filter { $0 >= 0 }.count)
            XCTAssertTrue(lines.allSatisfy { $0.agent == nil })
            let pauses = LyricInterludeTimeline.interludes(
                in: lines, detectionPolicy: .automatic(minimumInferredGapDuration: 4)
            )
            for (cue, next) in zip(cues, cues.dropFirst()) {
                let time = Double(abs(next)) / 100 - 0.01
                let active = LyricPlaybackTimeline.position(at: time, in: lines).highlightedLyricID
                if cue < 0 {
                    XCTAssertNil(active, "Expected silence at \(time)")
                } else {
                    let line = try XCTUnwrap(lines.first { $0.text == "\(prefix) \(cue)" })
                    XCTAssertEqual(active, line.id, "Lost focus at \(time)")
                    XCTAssertNil(LyricInterludeTimeline.position(at: time, in: pauses).focusedInterludeID)
                }
            }
        }
    }
    #endif

    func testVocalistEvidenceAndWordEndTimes() throws {
        let duet = try LocalLyricsDocument(embedded: "[00:01]男：一\n[00:03]女：二\n[00:05]合：三").resolve().lines
        XCTAssertEqual(duet.map { $0.agent?.alignment }, [.normal, .flipped, .normal])
        let enhanced = try LocalLyricsDocument(embedded: "[00:01]<00:01>Oh\n[00:10]<00:10>Hey<00:12>\n[00:21]Next").resolve().lines
        XCTAssertEqual(enhanced.first?.syllables.last?.endTime, 10)
        XCTAssertEqual(enhanced[1].explicitEndTime, 12)
        let timed = try LocalLyricsDocument(embedded: "[1000,1000](1000,6000,0)Oh\n[12000,1000](12000,1000,0)Next").resolve().lines
        XCTAssertEqual(LyricPlaybackTimeline.position(at: 6.9, in: timed).highlightedLyricID, timed.first?.id)
        let solo = try LocalLyricsDocument(embedded: """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
        <head><metadata><ttm:agent xml:id="a" type="person"/><ttm:agent xml:id="b" type="person"/></metadata></head>
        <body><div><p begin="00:00:01.000" end="00:00:05.000" ttm:agent="b">Test</p></div></body></tt>
        """).resolve().lines
        XCTAssertEqual(solo.first?.agent?.alignment, .normal)
    }

    func testEnhancedSquareTimestampLRCUsesAuthoredWordTiming() throws {
        let source = """
        [00:01.000]Hello [00:01.500]world[00:02.000]
        [00:01.000]你好 世界[00:02.000]
        [00:03.000]Next [00:03.500]line[00:04.000]
        """

        let lines = try LocalLyricsDocument(embedded: source).resolve().lines

        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0].text, "Hello world")
        XCTAssertEqual(lines[0].syllables.map(\.text), ["Hello ", "world"])
        XCTAssertEqual(lines[0].syllables[0].startTime, 1, accuracy: 0.0001)
        XCTAssertEqual(lines[0].syllables[0].endTime, 1.5, accuracy: 0.0001)
        XCTAssertEqual(lines[0].syllables[1].startTime, 1.5, accuracy: 0.0001)
        XCTAssertEqual(lines[0].syllables[1].endTime, 2, accuracy: 0.0001)
        XCTAssertEqual(lines[0].translation, "你好 世界")
        XCTAssertEqual(lines[1].text, "Next line")
        XCTAssertTrue(lines.allSatisfy(\.isSyllableSynced))
    }

    func testInlineEnglishLyricsKeepChineseLinesAsTranslation() throws {
        let source = """
        [00:01.000]I can't sleep tonight
        [00:01.000]今晚我无法入睡
        [00:03.000]The room is cold and quiet
        [00:03.000]房间又冷又安静
        [00:05.000]I keep thinking of you
        [00:05.000]我一直在想你
        """

        let lines = try LocalLyricsDocument(embedded: source).resolve().lines

        XCTAssertEqual(lines.map(\.text), [
            "I can't sleep tonight",
            "The room is cold and quiet",
            "I keep thinking of you",
        ])
        XCTAssertEqual(lines.map(\.translation), [
            "今晚我无法入睡",
            "房间又冷又安静",
            "我一直在想你",
        ])
    }

    func testEnhancedEnglishLyricsKeepEmbeddedChineseTranslation() throws {
        let source = """
        [00:38.466]They [00:38.633]told [00:38.824]him [00:39.031]don't [00:39.206]you [00:39.389]ever [00:39.776]come [00:40.071]around [00:40.614]here[00:41.013]
        [00:38.466]他们对他说：你还敢在这出现[00:41.013]
        [00:41.366]Don't [00:41.565]wanna [00:41.924]see [00:42.170]your [00:42.425]face [00:42.736]you [00:42.896]better [00:43.231]disappear[00:44.045]
        [00:41.366]不想再见到你，趁早消失[00:44.045]
        """

        let lines = try LocalLyricsDocument(embedded: source).resolve().lines

        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines.allSatisfy(\.isSyllableSynced))
        XCTAssertEqual(lines[0].text, "They told him don't you ever come around here")
        XCTAssertEqual(lines[0].translation, "他们对他说：你还敢在这出现")
        XCTAssertEqual(lines[1].translation, "不想再见到你，趁早消失")
    }

    func testSRTAndASSSubtitleLyricsKeepLineTiming() throws {
        let srt = """
        1
        00:00:01,000 --> 00:00:03,500
        First line

        2
        00:00:04,000 --> 00:00:05,000
        Second
        line
        """
        let srtLines = try LocalLyricsDocument(
            contentsOf: try temporaryLyricsFile(
                named: "sample.srt",
                contents: srt
            )
        ).resolve().lines
        XCTAssertEqual(srtLines.map(\.text), ["First line", "Second\nline"])
        XCTAssertEqual(srtLines[0].timingKind, .precise)
        XCTAssertTrue(srtLines.allSatisfy { $0.syllables.isEmpty })
        XCTAssertEqual(
            try XCTUnwrap(srtLines[0].duration),
            2.5,
            accuracy: 0.0001
        )

        let ass = """
        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:01.00,0:00:02.50,Default,,0,0,0,,Hello {\\\\i1}world
        """
        let assLines = try LocalLyricsDocument(
            contentsOf: try temporaryLyricsFile(
                named: "sample.ass",
                contents: ass
            )
        ).resolve().lines
        XCTAssertEqual(assLines.first?.text, "Hello world")
        XCTAssertEqual(
            try XCTUnwrap(assLines.first?.duration),
            1.5,
            accuracy: 0.0001
        )
        XCTAssertTrue(assLines.first?.syllables.isEmpty == true)
    }

    func testLineSynchronizedLRCDoesNotInventCharacterTiming() throws {
        let lines = try LocalLyricsDocument(
            embedded: "[00:10.00]谢谢你\n[00:14.00]下一句"
        ).resolve().lines

        let first = try XCTUnwrap(lines.first)
        XCTAssertEqual(first.timingKind, .lineSynchronized)
        XCTAssertTrue(first.syllables.isEmpty)
    }

    func testExplicitLRCBlankMarkersAreRecognizedAsPreciseInterludes() throws {
        let source = """
        [00:10.000]First vocal
        [00:12.000]
        [00:16.000]Second vocal
        [00:25.000]Third vocal
        """
        let lines = try LocalLyricsDocument(embedded: source).resolve().lines
        let candidates = LyricInterludeTimeline.candidates(in: lines)
        let interludes = LyricInterludeTimeline.interludes(
            from: candidates,
            detectionPolicy: .preciseTiming
        )

        XCTAssertEqual(interludes.count, 1)
        let interlude = try XCTUnwrap(interludes.first)
        XCTAssertEqual(interlude.startTime, 12, accuracy: 0.0001)
        XCTAssertEqual(interlude.countdownEndTime, 16, accuracy: 0.0001)

        let beforeAuthoredStart = LyricInterludeTimeline.position(
            at: 15.99,
            in: interludes
        )
        XCTAssertEqual(
            beforeAuthoredStart.focusedInterludeID,
            interlude.id
        )
        XCTAssertNil(
            LyricPlaybackTimeline.position(
                at: 15.99,
                in: lines
            ).highlightedLyricID
        )

        let beforeGap = LyricPlaybackTimeline.position(
            at: 11.99,
            in: lines
        )
        XCTAssertEqual(
            beforeGap.highlightedLyricID,
            lines.first?.id
        )

        let insideGap = LyricPlaybackTimeline.position(
            at: 12,
            in: lines
        )
        XCTAssertNil(insideGap.highlightedLyricID)
        XCTAssertFalse(
            insideGap.activeLyricIDs.contains(lines[0].id)
        )

        let atNextVocal = LyricPlaybackTimeline.position(
            at: 16,
            in: lines
        )
        XCTAssertEqual(atNextVocal.highlightedLyricID, lines[1].id)
        let atInterludeBoundary = LyricInterludeTimeline.position(
            at: 16,
            in: interludes
        )
        XCTAssertNil(atInterludeBoundary.focusedInterludeID)
        XCTAssertEqual(
            atNextVocal.highlightedLyricID,
            interlude.followingLyricID
        )
    }

    func testYRCWordTimingTTMLAndPlainText() throws {
        let yrc = try LocalLyricsDocument(
            embedded: "[1200,1000](1200,500,0)Hello (1700,500,0)world"
        ).resolve()
        XCTAssertEqual(yrc.lines.first?.text, "Hello world")
        XCTAssertEqual(yrc.lines.first?.syllables.count, 2)

        let ttml = try LocalLyricsDocument(
            embedded: """
            <tt xmlns="http://www.w3.org/ns/ttml"><body><div>
            <p begin="1s" end="4s">First line</p>
            </div></body></tt>
            """
        ).resolve()
        XCTAssertEqual(ttml.lines.first?.time, 1)
        XCTAssertEqual(ttml.lines.first?.text, "First line")

        XCTAssertThrowsError(
            try LocalLyricsDocument(
                embedded: "<!DOCTYPE tt [<!ENTITY x SYSTEM 'file:///secret'>]><tt>&x;</tt>"
            ).resolve()
        )

        let plainText = try LocalLyricsDocument(
            embedded: "[ar:Artist]\nOnly a line\nAnother line"
        ).resolve()
        XCTAssertTrue(plainText.lines.isEmpty)
        XCTAssertEqual(plainText.plainText, "Only a line\nAnother line")
    }

    func testFlacVorbisLyricsAndArtworkAreReadFromMetadataBlocks() throws {
        let lyricText = "[00:01.00]Line one\n[00:04.00]\n[00:07.00]Line two"
        let artwork = Data([0xff, 0xd8, 0xff, 0xd9])
        let comments = [
            "TITLE=Local test",
            "LYRICS=\(lyricText)",
            "METADATA_BLOCK_PICTURE=\(makePictureBlock(image: artwork).base64EncodedString())",
        ]
        var fileData = Data("fLaC".utf8)
        fileData.append(metadataBlock(type: 0, isLast: false, data: Data(repeating: 0, count: 34)))
        fileData.append(metadataBlock(type: 4, isLast: true, data: makeVorbisComments(comments)))

        let file = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString)
            .appendingPathExtension("flac")
        defer { try? FileManager.default.removeItem(at: file) }
        try fileData.write(to: file)

        let tags = try FLACTags.read(from: file, includeArtwork: true)
        XCTAssertEqual(tags["TITLE"], "Local test")
        XCTAssertEqual(tags.lyrics, lyricText)
        XCTAssertEqual(tags.artwork, artwork)

        let resolved = try LocalLyricsDocument(embedded: try XCTUnwrap(tags.lyrics)).resolve()
        XCTAssertEqual(resolved.lines.map(\.text), ["Line one", "Line two"])
        XCTAssertEqual(resolved.lines.first?.explicitEndTime, 4)
    }

    func testPlaybackQueueKeepsCurrentSongWhenUpcomingSongsMove() {
        let amber = song(id: -1, name: "Amber")
        let blue = song(id: -2, name: "Blue")
        let copper = song(id: -3, name: "Copper")
        var queue = PlaybackQueue()
        queue.replace(with: [amber, blue, copper], startingAt: 0)

        queue.moveUpcomingSongs(
            fromOffsets: IndexSet(integer: 0),
            toOffset: 2,
            wraps: false
        )

        XCTAssertEqual(queue.currentSong?.name, "Amber")
        XCTAssertEqual(
            queue.upcomingIndices(wraps: false).map { queue.songs[$0].name },
            ["Copper", "Blue"]
        )
        XCTAssertTrue(queue.move(by: 1, wraps: false))
        XCTAssertEqual(queue.currentSong?.name, "Copper")
        XCTAssertTrue(queue.move(by: 1, wraps: false))
        XCTAssertEqual(queue.currentSong?.name, "Blue")
        XCTAssertFalse(queue.move(by: 1, wraps: false))
    }

    @MainActor
    func testEditedMetadataAndFavoritesSurviveRescanAndRestart() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = FileManager.default.temporaryDirectory.appending(path: suite)
        let music = root.appending(path: "Music")
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let audio = music.appending(path: "Original.wav")
        let originalData = makeWaveFile()
        try originalData.write(to: audio)
        let local = LocalMusicLibrary(root: root.appending(path: "Library"), legacyRoot: music)
        try await local.rescanFolders()
        let store = LibraryStore(localMusic: local, defaults: defaults)
        await store.refresh()
        let song = try XCTUnwrap(store.songs.first)
        let single = try XCTUnwrap(store.albums.first)
        XCTAssertEqual(single.name, song.name)
        XCTAssertEqual(store.songs(in: single).map(\.id), [song.id])
        let favorites = try XCTUnwrap(store.ownedPlaylists.first)
        XCTAssertFalse(store.canDelete(favorites))
        XCTAssertTrue(store.favoriteSongs.isEmpty)
        try await store.add(song: song, to: favorites)
        XCTAssertTrue(store.contains(song: song))
        try await store.createPlaylist(name: "Other")
        let other = try XCTUnwrap(store.userPlaylists.first)
        try await store.add(song: song, to: other)
        var edited = try await local.metadata(for: song.id)
        edited.title = "Updated"
        edited.artist = "Artist"
        edited.album = "Album"
        edited.albumArtist = "Band"
        edited.trackNumber = 7
        edited.discNumber = 2
        let image = Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lV0AAAAASUVORK5CYII="
        )!
        try await local.updateMetadata(edited, artwork: image)
        let artworkRecord = try await local.metadata(for: song.id)
        let artworkName = try XCTUnwrap(artworkRecord.artworkName)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: root.appending(path: "Library").appending(path: String(song.id)).appending(path: artworkName).path
        ))
        XCTAssertNotEqual(try Data(contentsOf: audio), originalData)
        try await local.rescanFolders()
        let record = try await local.metadata(for: song.id)
        XCTAssertEqual(record.title, "Updated")
        XCTAssertEqual(record.artist, "Artist")
        XCTAssertEqual(record.album, "Album")
        XCTAssertEqual(record.albumArtist, "Band")
        XCTAssertEqual(record.trackNumber, 7)
        XCTAssertEqual(record.discNumber, 2)
        XCTAssertEqual(record.artworkName, artworkName)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: root.appending(path: "Library").appending(path: String(song.id)).appending(path: artworkName).path
        ))
        let restored = LibraryStore(localMusic: local, defaults: defaults)
        await restored.refresh()
        XCTAssertEqual(restored.albums.map(\.name), ["Album"])
        XCTAssertEqual(restored.songs(in: try XCTUnwrap(restored.albums.first)).map(\.id), [song.id])
        XCTAssertEqual(restored.ownedPlaylists.map(\.id), [favorites.id, other.id])
        XCTAssertEqual(restored.favoriteSongs.map(\.name), ["Updated"])
        try await restored.remove(song: song, from: favorites)
        XCTAssertFalse(restored.contains(song: song))
        restored.toggle(song: song)
        XCTAssertEqual(restored.ownedPlaylists.first?.tracks.map(\.id), [song.id])
        restored.toggle(song: song)
        XCTAssertEqual(restored.ownedPlaylists.first?.trackCount, 0)
        XCTAssertEqual(restored.userPlaylists.first?.trackCount, 1)
        try makeWaveFile(seconds: 4).write(to: audio)
        try await local.rescanFolders()
        let replaced = try await local.metadata(for: song.id)
        XCTAssertEqual(replaced.durationMS, 4000)
    }

    @MainActor
    func testTransferHistoryTerminalStatesAndRecovery() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = TransferHistory(defaults: defaults)
        let jobs = history.enqueue(.watch, ["A", "B", "C"])
        history.update(jobs[0], .sending, fraction: 0.5)
        history.update(jobs[1], .failed, detail: "Disconnected")
        history.update(jobs[1], .completed)
        history.update(jobs[2], .completed)
        history.save()
        let recovered = TransferHistory(defaults: defaults)
        XCTAssertEqual(recovered.entries.map(\.phase), [.interrupted, .failed, .completed])
        XCTAssertEqual(recovered.entries[0].fraction, 0.5)
        XCTAssertEqual(recovered.entries[1].detail, "Disconnected")
        history.clearFinished()
        XCTAssertEqual(history.entries.map(\.id), [jobs[0]])
        history.update(jobs[0], .completed)
        history.clearFinished()
        XCTAssertTrue(TransferHistory(defaults: defaults).entries.isEmpty)
        let largeBatch = history.enqueue(.file, (0..<305).map { String($0) })
        for id in largeBatch.dropLast(2) { history.update(id, .completed) }
        history.save()
        XCTAssertEqual(history.entries.count, 302)
        XCTAssertEqual(history.entries.suffix(2).map(\.id), Array(largeBatch.suffix(2)))
        history.clearFinished()
        XCTAssertEqual(history.entries.map(\.id), Array(largeBatch.suffix(2)))
    }

    func testNestedScanPreservesIdentityLyricsAndHiddenSongs() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let music = root.appending(path: "Music")
        let album = music.appending(path: "Album")
        try FileManager.default.createDirectory(at: album, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let audio = album.appending(path: "Track.wav")
        let manual = root.appending(path: "Manual.lrc")
        try makeWaveFile().write(to: audio)
        try makeWaveFile().write(to: music.appending(path: "Sibling.wav"))
        try "[00:00.500]Custom".write(to: manual, atomically: true, encoding: .utf8)
        let library = LocalMusicLibrary(root: root.appending(path: "Library"), legacyRoot: music)
        try await library.rescanFolders()
        let initial = try await library.tracks()
        let original = try XCTUnwrap(initial.first { $0.title == "Track" })
        XCTAssertNotNil(original.addedAt)
        try await library.importLyrics(manual, for: original.id)
        try makeWaveFile(seconds: 4).write(to: audio)
        try await library.scan(album)
        let rescanned = try await library.tracks()
        XCTAssertEqual(rescanned.map(\.id), initial.map(\.id))
        let track = try XCTUnwrap(rescanned.first { $0.id == original.id })
        XCTAssertEqual(track.durationMS, 4000)
        XCTAssertEqual(track.addedAt, original.addedAt)
        XCTAssertEqual(track.location?.relativePath, "Album/Track.wav")
        try await library.removeFromLibrary(original.id)
        try await library.rescanFolders()
        let hidden = try await library.tracks()
        XCTAssertEqual(hidden.map(\.title), ["Sibling"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: audio.path))
        try await library.scan(album)
        let restored = try await library.tracks()
        XCTAssertEqual(restored.map(\.id), initial.map(\.id))
        let lyrics = try await library.localLyrics(for: original.id)
        XCTAssertEqual(lyrics?.lines.first?.text, "Custom")
    }

    func testOverlappingFolderGrantsKeepTheOriginalTrackAndOwner() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let parent = root.appending(path: "External")
        let child = parent.appending(path: "Child")
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        let audio = child.appending(path: "Track.wav")
        try makeWaveFile().write(to: audio)
        let library = LocalMusicLibrary(root: root.appending(path: "Store"), legacyRoot: root.appending(path: "Documents"))
        try await library.scan(child)
        let initial = try await library.tracks()
        let first = try XCTUnwrap(initial.first)
        try await library.scan(parent)
        try makeWaveFile(seconds: 4).write(to: audio)
        try await library.rescanFolders()
        let updated = try await library.tracks()
        XCTAssertEqual(updated.map(\.id), [first.id])
        XCTAssertEqual(updated.first?.location?.folderID, first.location?.folderID)
        XCTAssertEqual(updated.first?.location?.relativePath, "Track.wav")
        XCTAssertEqual(updated.first?.durationMS, 4000)
        let source = try await library.source(for: first.id)
        XCTAssertEqual(source.url.resolvingSymlinksInPath().path, audio.resolvingSymlinksInPath().path)
    }

    @MainActor
    func testPartialLibraryUpgradeCanResumeWithoutDuplicatingOrReliking() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appending(path: suite)
        let music = root.appending(path: "Music")
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let local = LocalMusicLibrary(root: root.appending(path: "Library"), legacyRoot: music)
        let migration = LegacyLibraryMigration(support: root, defaults: defaults)
        let playback = PlaybackPersistence(defaults: defaults)
        let old = """
        {"favorites":["A.wav","B.wav"],"recent":["B.wav"],
         "playlists":[{"id":"\(UUID().uuidString)","name":"Mix","trackPaths":["A.wav","B.wav"]}]}
        """
        try old.write(to: root.appending(path: "library.json"), atomically: true, encoding: .utf8)
        try makeWaveFile().write(to: music.appending(path: "B.wav"))
        let hash = SHA256.hash(data: Data("B.wav".utf8)).map { String(format: "%02x", $0) }.joined()
        let legacyLyrics = root.appending(path: "Lyrics/\(hash).lrc", directoryHint: .notDirectory)
        // Simulate an override that is visible but cannot yet be read as a file.
        try FileManager.default.createDirectory(at: legacyLyrics, withIntermediateDirectories: true)
        let first = LibraryStore(localMusic: local, defaults: defaults)
        try await local.rescanFolders()
        try await migration.run(library: first, playback: playback, scanCompleted: false)
        await first.refresh()
        let existing = try XCTUnwrap(first.favoriteSongs.first)
        XCTAssertEqual(existing.name, "B")
        first.toggle(song: existing)
        try FileManager.default.removeItem(at: legacyLyrics)
        try "[00:01.00]Restored".write(to: legacyLyrics, atomically: true, encoding: .utf8)
        try makeWaveFile().write(to: music.appending(path: "A.wav"))
        let second = LibraryStore(localMusic: local, defaults: defaults)
        try await local.rescanFolders()
        try await migration.run(library: second, playback: playback)
        try await migration.run(library: second, playback: playback)
        await second.refresh()
        XCTAssertEqual(second.favoriteSongs.map(\.name), ["A"])
        XCTAssertEqual(second.recentSongs.map(\.name), ["B"])
        let lyrics = try await local.localLyrics(for: existing.id)
        XCTAssertEqual(lyrics?.lines.first?.text, "Restored")
        XCTAssertEqual(second.userPlaylists.count, 1)
        let tracks = try XCTUnwrap(second.userPlaylists.first?.tracks)
        XCTAssertEqual(tracks.map(\.name), ["A", "B"])
    }

    func testRemovingQueueEntriesPreservesDuplicateIndexAndShuffleOrder() {
        let a = song(id: -1, name: "A")
        let b = song(id: -2, name: "B")
        let c = song(id: -3, name: "C")
        var queue = PlaybackQueue()
        queue.replace(with: [a, b, a, c], startingAt: 2, shuffleOrder: [1, 2, 3, 0])
        let updated = song(id: a.id, name: "Retagged")
        queue.reconcile(with: [a.id: updated, c.id: c])
        XCTAssertEqual(queue.currentIndex, 1)
        XCTAssertEqual(queue.songs.map(\.name), ["Retagged", "Retagged", "C"])
        XCTAssertEqual(queue.persistedShuffleOrder, [1, 2, 0])
        XCTAssertTrue(queue.isShuffled)
        queue.reconcile(with: [c.id: c])
        XCTAssertEqual(queue.currentSong?.name, "C")
        queue.reconcile(with: [:])
        XCTAssertNil(queue.currentSong)
        XCTAssertTrue(queue.songs.isEmpty)
        XCTAssertFalse(queue.isShuffled)
    }

    @MainActor
    func testSupersededLyricReadCannotOverwriteNextSong() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let local = LocalMusicLibrary(root: root)
        let store = LyricsStore(localMusic: local)
        let first = song(id: -1, name: "A")
        let second = song(id: -2, name: "B")
        for track in [first, second] {
            let url = root.appending(path: track.name + ".lrc")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try "[00:01.000]\(track.name)".write(to: url, atomically: true, encoding: .utf8)
            try await local.importLyrics(url, for: track.id)
        }
        let task = Task { @MainActor in await store.load(for: first) }
        while store.songID == nil { await Task.yield() }
        await store.load(for: second)
        await task.value
        XCTAssertEqual(store.songID, second.id)
        XCTAssertEqual(store.lyrics.map(\.text), ["B"])
        XCTAssertFalse(store.isLoading)
    }

    private func song(id: Int, name: String) -> Song {
        Song(
            id: id,
            name: name,
            artists: [Artist(id: id, name: "Test Artist")]
        )
    }

    private func makeVorbisComments(_ comments: [String]) -> Data {
        var data = Data()
        appendLittleEndian(UInt32(4), to: &data)
        data.append(Data("test".utf8))
        appendLittleEndian(UInt32(comments.count), to: &data)
        for comment in comments {
            let bytes = Data(comment.utf8)
            appendLittleEndian(UInt32(bytes.count), to: &data)
            data.append(bytes)
        }
        return data
    }

    private func makePictureBlock(image: Data) -> Data {
        var data = Data()
        appendBigEndian(UInt32(3), to: &data)
        let mime = Data("image/jpeg".utf8)
        appendBigEndian(UInt32(mime.count), to: &data)
        data.append(mime)
        appendBigEndian(UInt32(0), to: &data) // Empty description.
        for _ in 0..<4 { appendBigEndian(UInt32(1), to: &data) }
        appendBigEndian(UInt32(image.count), to: &data)
        data.append(image)
        return data
    }

    private func metadataBlock(type: UInt8, isLast: Bool, data: Data) -> Data {
        let size = data.count
        var result = Data([
            type | (isLast ? 0x80 : 0),
            UInt8((size >> 16) & 0xff),
            UInt8((size >> 8) & 0xff),
            UInt8(size & 0xff),
        ])
        result.append(data)
        return result
    }

    private func appendLittleEndian(_ value: UInt32, to data: inout Data) {
        var value = value.littleEndian
        withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
    }

    private func appendBigEndian(_ value: UInt32, to data: inout Data) {
        var value = value.bigEndian
        withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
    }

    @MainActor private final class SavedServiceCounts {
        var values: [UUID: Int] = [:]
    }

    func testServiceLimitCountsOnlyReplacementOnce() throws {
        let id = UUID()
        let empty = ServiceImportLimit(local: 0, counts: [:], serviceID: id)
        XCTAssertNoThrow(try empty.check(10))
        XCTAssertThrowsError(try empty.check(11))
        let saved = [id: 3, UUID(): 2]
        let new = ServiceImportLimit(local: 3, counts: saved, serviceID: UUID())
        XCTAssertFalse(new.replacing)
        XCTAssertEqual(new.remaining, 2)
        XCTAssertNoThrow(try new.check(2))
        XCTAssertThrowsError(try new.check(3))
        let refresh = ServiceImportLimit(local: 3, counts: saved, serviceID: id)
        XCTAssertTrue(refresh.replacing)
        XCTAssertEqual(refresh.remaining, 2)
        XCTAssertNoThrow(try refresh.check(5))
        XCTAssertThrowsError(try refresh.check(6))
    }

    @MainActor
    func testServiceLimitBlocksWholeBatchAndPreservesSavedCatalog() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let box = SavedServiceCounts()
        let id = UUID()
        let store = root.appending(path: "Store")
        let free = LocalMusicLibrary(root: store, serviceCounts: { await box.values }, proAccess: { false })
        let audio = root.appending(path: "Local.wav")
        try makeWaveFile(seconds: 1).write(to: audio)
        try await free.importFile(audio)
        try await free.commitService(id: id, count: 9) { box.values[id] = 9 }
        for service in [UUID(), id] {
            do {
                try await free.commitService(id: service, count: 10) { box.values[service] = 10 }
                XCTFail("Over-limit service was published")
            } catch let limit as ServiceImportLimit {
                XCTAssertEqual(limit.remaining, 0)
                XCTAssertEqual(limit.replacing, service == id)
            }
        }
        XCTAssertEqual(box.values, [id: 9])
        let extra = root.appending(path: "Extra.wav")
        try makeWaveFile(seconds: 2).write(to: extra)
        do { try await free.importFile(extra); XCTFail("Local import ignored remote catalog") }
        catch is ImportLimitReached {}
        try await free.commitService(id: id, count: 8) { box.values[id] = 8 }
        try await free.importFile(extra)
        let tracks = try await free.tracks()
        XCTAssertEqual(tracks.count, 2)
        let pro = LocalMusicLibrary(root: store, serviceCounts: { await box.values }, proAccess: { true })
        try await pro.commitService(id: id, count: 200) { box.values[id] = 200 }
        XCTAssertEqual(box.values[id], 200)
    }

    @MainActor
    func testConcurrentServiceImportsRecheckAtCommit() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let box = SavedServiceCounts()
        let library = LocalMusicLibrary(root: root, serviceCounts: { await box.values }, proAccess: { false })
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<4 {
                let id = UUID()
                group.addTask {
                    do {
                        try await library.commitService(id: id, count: 5) {
                            await Task.yield()
                            box.values[id] = 5
                        }
                    } catch is ServiceImportLimit {}
                }
            }
            try await group.waitForAll()
        }
        XCTAssertEqual(box.values.count, 2)
    }

    func testNearbyServicesAndEditablePrefixes() throws {
        for kind in MusicServiceKind.allCases {
            let prefix = kind.addressPrefix
            XCTAssertEqual(prefix, kind == .smb ? "smb://" : "https://")
            XCTAssertThrowsError(try MusicService.make(id: UUID(), kind: kind, name: "", address: prefix,
                                                       port: "", https: true, username: "user", domain: ""))
            let service = try MusicService.make(id: UUID(), kind: kind, name: "", address: prefix + prefix + "music.local",
                                                port: "", https: true, username: "user", domain: "")
            XCTAssertEqual(service.url.host, "music.local")
        }
        XCTAssertEqual(MusicServiceKind.navidrome.normalizedAddress("https://http://demo.local:4533"), "http://demo.local:4533")
        let smb = NearbyMusicService.resolve(type: "_smb._tcp.", name: "NAS", host: "NAS.local.", port: 445, txt: [:])
        XCTAssertEqual(smb?.url.absoluteString, "smb://nas.local:445")
        let web = NearbyMusicService.resolve(type: "_webdavs._tcp.", name: "fnOS", host: "nas.local.", port: 8443, txt: ["path": "/dav"])
        XCTAssertEqual(web?.kind, .fnDrive)
        XCTAssertEqual(web?.url.absoluteString, "https://nas.local:8443/dav")
        XCTAssertEqual(NearbyMusicService.resolve(type: "_http._tcp", name: "Navidrome", host: "nas.local", port: 4533, txt: [:])?.kind, .navidrome)
        XCTAssertNil(NearbyMusicService.resolve(type: "_http._tcp", name: "Printer", host: "printer.local", port: 8080, txt: [:]))
        XCTAssertNil(NearbyMusicService.resolve(type: "_smb._tcp", name: "Invalid", host: "user@host", port: 445, txt: [:]))
    }

    func testSMBInitialReadRebuildsConnectionOnlyForTransientErrors() async throws {
        var attempts = [Bool]()
        let result = try await MusicShare.firstSMBRead { retry in
            attempts.append(retry)
            if !retry { throw POSIXError(.EPERM) }
            return "Music"
        }
        XCTAssertEqual(result, "Music")
        XCTAssertEqual(attempts, [false, true])
        attempts = []
        do {
            try await MusicShare.firstSMBRead { retry -> Void in
                attempts.append(retry)
                throw POSIXError(.EACCES)
            }
            XCTFail("Authentication errors must propagate")
        } catch let error as POSIXError { XCTAssertEqual(error.code, .EACCES) }
        XCTAssertEqual(attempts, [false])
    }

    func testFreeImportsCountVisibleSongsAcrossConcurrentRequests() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = LocalMusicLibrary(root: root.appending(path: "Store"), proAccess: { false })
        let files = (1...13).map { root.appending(path: "Song\($0).wav") }
        let audio = makeWaveFile(seconds: 1)
        for file in files { try audio.write(to: file) }
        let imported = try await withThrowingTaskGroup(of: URL?.self) { group in
            for file in files {
                group.addTask {
                    do { try await library.importFile(file); return file }
                    catch is ImportLimitReached { return nil }
                }
            }
            var result = [URL]()
            for try await file in group { if let file { result.append(file) } }
            return result
        }
        XCTAssertEqual(imported.count, 10)
        let repeated = try XCTUnwrap(imported.first)
        let id = try await library.importFile(repeated)
        let lyrics = root.appending(path: "extra.lrc")
        try "[00:00.00]Extra".write(to: lyrics, atomically: true, encoding: .utf8)
        try await library.importLyrics(lyrics, for: id)
        let before = try await library.tracks()
        XCTAssertEqual(before.count, 10)
        try await library.removeFromLibrary(id)
        let fresh = try XCTUnwrap(files.first { !imported.contains($0) })
        try await library.importFile(fresh)
        let after = try await library.tracks()
        XCTAssertEqual(after.count, 10)
        XCTAssertFalse(after.contains { $0.id == id })
    }

    func testFolderLimitRestorationAndRevocationKeepExistingLibrary() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let music = root.appending(path: "Music")
        let store = root.appending(path: "Store")
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let audio = makeWaveFile(seconds: 1)
        for i in 1...12 { try audio.write(to: music.appending(path: "Folder\(i).wav")) }
        let free = LocalMusicLibrary(root: store, legacyRoot: music, proAccess: { false })
        do { try await free.scan(music); XCTFail("Expected a partial import") }
        catch is ImportLimitReached {}
        let ten = try await free.tracks()
        XCTAssertEqual(ten.count, 10)
        let removed = try XCTUnwrap(ten.first)
        try await free.removeFromLibrary(removed.id)
        do { try await free.rescanFolders(); XCTFail("One song still exceeds Free") }
        catch is ImportLimitReached {}
        let restored = try await free.tracks()
        XCTAssertEqual(restored.count, 10)
        XCTAssertFalse(restored.contains { $0.id == removed.id })
        let pro = LocalMusicLibrary(root: store, legacyRoot: music, proAccess: { true })
        try await pro.scan(music)
        let all = try await pro.tracks()
        XCTAssertEqual(all.count, 12)
        let revoked = LocalMusicLibrary(root: store, legacyRoot: music, proAccess: { false })
        try await revoked.rescanFolders()
        let extra = root.appending(path: "Extra.wav")
        try audio.write(to: extra)
        do { try await revoked.importFile(extra); XCTFail("Revoked Pro cannot import") }
        catch is ImportLimitReached {}
        let kept = try await revoked.tracks()
        XCTAssertEqual(kept.map(\.id), all.map(\.id))
    }

    private func makeWaveFile(seconds: Int = 3) -> Data {
        let sampleRate = 12_000
        let sampleCount = sampleRate * seconds
        var data = Data("RIFF".utf8)
        appendLittleEndian(UInt32(sampleCount * 2 + 36), to: &data)
        data.append(Data("WAVEfmt ".utf8))
        appendLittleEndian(UInt32(16), to: &data)
        appendLittleEndian(UInt16(1), to: &data)
        appendLittleEndian(UInt16(1), to: &data)
        appendLittleEndian(UInt32(sampleRate), to: &data)
        appendLittleEndian(UInt32(sampleRate * 2), to: &data)
        appendLittleEndian(UInt16(2), to: &data)
        appendLittleEndian(UInt16(16), to: &data)
        data.append(Data("data".utf8))
        appendLittleEndian(UInt32(sampleCount * 2), to: &data)
        for index in 0..<sampleCount {
            let sample = Int16(
                (sin(2 * Double.pi * Double(index) * 220 / Double(sampleRate)) * 150)
                    .rounded()
            )
            appendLittleEndian(sample, to: &data)
        }
        return data
    }

    private func temporaryLyricsFile(
        named name: String,
        contents: String
    ) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString)-\(name)")
        try contents.write(to: url, atomically: true, encoding: .utf8)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: url)
        }
        return url
    }

    private func appendLittleEndian<T: FixedWidthInteger>(
        _ value: T,
        to data: inout Data
    ) {
        var value = value.littleEndian
        withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
    }
}
