import Foundation
import XCTest
@testable import YuBing

final class MusicCoreTests: XCTestCase {
    private let amber = LocalTrack(id: "Amber.wav", title: "Amber", artist: "Kaye", album: "Night", discNumber: 2)
    private let blue = LocalTrack(id: "Blue.wav", title: "Blue", artist: "Kaye", album: "Night", discNumber: 1)
    private let copper = LocalTrack(id: "Copper.wav", title: "Copper")

    func testQueueReorderAndShuffleKeepCurrentTrack() {
        var queue = PlaybackQueue()
        queue.replace(with: [amber, blue, copper], startingAt: 1, shuffleOrder: [1, 0, 2])
        XCTAssertEqual(queue.currentSong, blue)
        XCTAssertEqual(queue.upcomingIndices(wraps: false), [0, 2])
        queue.insertNext(copper)
        XCTAssertEqual(queue.upcomingIndices(wraps: false), [2, 0, 3])
        queue.moveUpcomingSongs(fromOffsets: [2], toOffset: 0, wraps: false)
        XCTAssertEqual(queue.upcomingIndices(wraps: false), [3, 2, 0])
        queue.removeUpcoming(at: 0)
        XCTAssertEqual(queue.currentSong, blue)
        XCTAssertEqual(queue.upcomingIndices(wraps: false), [2, 1])
        XCTAssertTrue(queue.move(by: 1, wraps: false))
        XCTAssertEqual(queue.currentSong, copper)
    }

    func testRestoreFiltersMissingFilesWithoutLosingOccurrences() throws {
        var queue = PlaybackQueue()
        queue.replace(with: [amber, blue, amber, copper], startingAt: 2, shuffleOrder: [2, 0, 1, 3])
        let save = PlaybackSnapshot(queue: queue, repeatMode: .one, position: 42)
        let (restored, repeatMode, position) = try XCTUnwrap(save.restored(using: [amber.id: amber, copper.id: copper]))
        XCTAssertEqual(restored.songs.map(\.id), [amber.id, amber.id, copper.id])
        XCTAssertEqual(restored.currentIndex, 1)
        XCTAssertEqual(restored.persistedShuffleOrder, [1, 0, 2])
        XCTAssertEqual(position, 42)
        XCTAssertEqual(repeatMode, .one)
        let (_, _, lostPosition) = try XCTUnwrap(save.restored(using: [copper.id: copper]))
        XCTAssertEqual(lostPosition, 0)
    }

    func testLRCOffsetWordTimingAndLineFocus() throws {
        let result = LocalLyrics.parse("[offset:+250]\n[00:01.00]<00:01.00>Hello <00:02.00>world\n[00:03.00]Next")
        let first = try XCTUnwrap(result.timed.first)
        XCTAssertEqual(first.time, 0.75, accuracy: 0.0001)
        XCTAssertEqual(first.text, "Hello world")
        XCTAssertEqual(first.syllables.map(\.text), ["Hello ", "world"])
        XCTAssertEqual(LyricPlaybackTimeline.position(at: 1.5, in: result.timed).highlightedLyricID, first.id)
        XCTAssertEqual(LyricPlaybackTimeline.position(at: 3.5, in: result.timed).highlightedLyricID, result.timed.last?.id)
    }

    func testYRCAndTTML() {
        let yrc = LocalLyrics.parse("[1200,1000](1200,500,0)Hello (1700,500,0)world", format: "yrc")
        XCTAssertEqual(yrc.timed.first?.syllables.count, 2)
        let ttml = LocalLyrics.parse("<tt xmlns=\"http://www.w3.org/ns/ttml\"><body><div><p begin=\"1s\" end=\"4s\">Text</p></div></body></tt>", format: "ttml")
        XCTAssertEqual(ttml.timed.first?.text, "Text")
        XCTAssertTrue(LocalLyrics.parse("<!DOCTYPE tt [<!ENTITY a SYSTEM 'file:///secret'>]><tt>&a;</tt>", format: "ttml").isEmpty)
        XCTAssertEqual(LocalLyrics.parse("[ar:Artist]\nOnly a line").plain, "Only a line")
    }

    func testLibraryMigratesFavoritesAndPlaylistPaths() throws {
        let suite = "YuBingTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let liked = LocalPlaylist(name: "我喜欢", trackPaths: [blue.id])
        let list = LocalPlaylist(name: "Night", trackPaths: [blue.id, amber.id])
        defaults.set([amber.id], forKey: "folio.favoritePaths")
        defaults.set([amber.id], forKey: "folio.recentPaths")
        defaults.set(liked.id.uuidString, forKey: "yubing.likedMusicPlaylistID")
        defaults.set(try JSONEncoder().encode([liked, list]), forKey: "yubing.musicPlaylists")
        let migrated = LibraryPreferences.migrate(from: defaults)
        XCTAssertEqual(migrated.favorites, [amber.id, blue.id])
        XCTAssertEqual(migrated.recent, [amber.id])
        XCTAssertEqual(migrated.playlists, [list])
    }

    func testManagedImportMaintainsSidecarsAndDoesNotOverwrite() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let source = root.appendingPathComponent("Incoming")
        let paths = LibraryPaths(library: root.appendingPathComponent("Library"), support: root.appendingPathComponent("Support"), artwork: root.appendingPathComponent("Artwork"))
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let song = source.appendingPathComponent("Amber.wav")
        let lyric = source.appendingPathComponent("Amber.LRC")
        let wav = SimulatorFixtures.tone(seconds: 3)
        try wav.write(to: song)
        try Data("[00:00.00]First line".utf8).write(to: lyric)
        let disk = LibraryDisk(paths: paths)
        let first = try await disk.importSelections([source])
        let second = try await disk.importSelections([source])
        XCTAssertEqual(first.added, 1)
        XCTAssertEqual(second.existing, 1)
        XCTAssertEqual(try Data(contentsOf: song), wav)
        let managedRoot = try await disk.importSelections([paths.library])
        let managedSubfolder = try await disk.importSelections([paths.library.appendingPathComponent("Imports", isDirectory: true)])
        XCTAssertEqual(managedRoot.added, 0)
        XCTAssertEqual(managedRoot.existing, 1)
        XCTAssertEqual(managedSubfolder.added, 0)
        XCTAssertEqual(managedSubfolder.existing, 1)
        let index = try await disk.index()
        XCTAssertEqual(index.tracks.count, 1)
        let scanned = try XCTUnwrap(index.tracks.first)
        XCTAssertEqual(scanned.duration, 3, accuracy: 0.3)
        let lyrics = await disk.lyrics(for: scanned)
        XCTAssertEqual(lyrics.timed.first?.text, "First line")
        XCTAssertThrowsError(try paths.trackURL("../Incoming/Amber.wav"))
        let override = source.appendingPathComponent("other.lrc")
        try Data("[00:00.00]Attached line".utf8).write(to: override)
        _ = try await disk.attachLyrics(override, to: scanned)
        let replaced = await disk.lyrics(for: scanned)
        XCTAssertEqual(replaced.timed.first?.text, "Attached line")
        try SimulatorFixtures.tone(seconds: 4, frequency: 440).write(to: song)
        let collision = try await disk.importSelections([source])
        XCTAssertEqual(collision.added, 1)
        let updated = try await disk.index()
        XCTAssertEqual(updated.tracks.count, 2)
        XCTAssertTrue(updated.tracks.contains(where: { $0.id == scanned.id }))
    }

    @MainActor func testTwoConcurrentImportsKeepBothSelections() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let source = root.appendingPathComponent("Incoming")
        let paths = LibraryPaths(library: root.appendingPathComponent("Library"), support: root.appendingPathComponent("Support"), artwork: root.appendingPathComponent("Artwork"))
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let a = source.appendingPathComponent("Amber.wav")
        let b = source.appendingPathComponent("Blue.wav")
        try SimulatorFixtures.tone(seconds: 1).write(to: a)
        try SimulatorFixtures.tone(seconds: 1, frequency: 440).write(to: b)
        let library = LibraryStore(paths: paths)
        async let first: Void = library.importFiles([a])
        async let second: Void = library.importFiles([b])
        _ = await (first, second)
        XCTAssertTrue(library.ready)
        XCTAssertNil(library.failure)
        XCTAssertEqual(library.tracks.map(\.title), ["Amber", "Blue"])
    }

    func testSearchAndAlbumOrder() {
        XCTAssertTrue(amber.matches("amBER night"))
        XCTAssertFalse(amber.matches("Blue Night"))
        XCTAssertTrue(amber.matches("  "))
        XCTAssertEqual(TrackGroup.albums(from: [amber, blue])[0].tracks, [blue, amber])
    }

    func testPlaybackClockFollowsSeeksAndDoesNotAdvanceWhenPaused() {
        var timer = PlaybackTimelineClock()
        let now = Date(timeIntervalSince1970: 100)
        timer.reanchor(to: 12, rate: 1, at: now)
        XCTAssertEqual(timer.position(at: now.addingTimeInterval(3), duration: 60), 15)
        timer.reanchor(to: 5, rate: 0, at: now.addingTimeInterval(3))
        XCTAssertEqual(timer.position(at: now.addingTimeInterval(10), duration: 60), 5)
    }
}
