import CryptoKit
import Foundation

/// Reads earlier YuBing data in place. Audio files stay in the original Documents folder.
@MainActor
struct LegacyLibraryMigration {
    private static let key = "yubing.didMigrateLibraryToMeloX"
    private static let partialKey = "yubing.migratedTrackIDs"
    let support: URL
    let defaults: UserDefaults

    init(support: URL = URL.applicationSupportDirectory.appending(path: "YuBing Music"),
         defaults: UserDefaults = .standard) {
        self.support = support
        self.defaults = defaults
    }

    func run(library: LibraryStore, playback: PlaybackPersistence, scanCompleted: Bool = true) async throws {
        guard !defaults.bool(forKey: Self.key) else { return }
        let localMusic = library.localMusic
        let records = try await localMusic.storedTracks()
        var byPath = [String: LocalMusicTrack]()
        for record in records {
            if let location = record.location, location.folderID == LocalMusicLibrary.legacyFolderID {
                byPath[location.relativePath] = record
            }
        }

        let migrated = Set(defaults.array(forKey: Self.partialKey) as? [Int] ?? [])
        // A prior interrupted migration may already have written an override.
        let oldLyrics = support.appending(path: "Lyrics")
        var lyricsCompleted = true
        // The lyric override has its own existence check. A failed read must be
        // retried even when this song's favorite and playlist data were saved.
        for (path, record) in byPath {
            try Task.checkCancellation()
            let hash = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
            let override = ["yrc", "ttml", "lrc", "txt"].lazy.map {
                oldLyrics.appending(path: hash).appendingPathExtension($0)
            }.first { FileManager.default.fileExists(atPath: $0.path) }
            if let override {
                do { try await localMusic.migrateLyricsIfValid(override, for: record.id) }
                catch {
                    lyricsCompleted = false
                    library.reportError(error)
                }
            }
        }

        let previous = try decode(LegacyLibrary.self, at: support.appending(path: "library.json")) ?? legacyDefaults()
        do {
            if playback.load() == nil,
               let queue = try decode(LegacyQueue.self, at: support.appending(path: "queue.json")),
               let snapshot = queue.snapshot(using: byPath, root: localMusic.root) {
                playback.save(snapshot)
            }
        } catch { library.reportError(error) }
        try Task.checkCancellation()
        library.mergeMigrated(
            favorites: Set(previous.favorites.compactMap { byPath[$0]?.id }).subtracting(migrated),
            recent: previous.recent.compactMap { byPath[$0]?.id }.filter { !migrated.contains($0) },
            collections: previous.playlists.map { playlist in
                (playlist.id, playlist.name, playlist.trackPaths.compactMap { byPath[$0]?.id })
            },
            previouslyMigrated: migrated
        )
        if scanCompleted && lyricsCompleted {
            defaults.set(true, forKey: Self.key)
            defaults.removeObject(forKey: Self.partialKey)
        } else {
            defaults.set(Array(migrated.union(byPath.values.map(\.id))), forKey: Self.partialKey)
        }
    }

    private func decode<Value: Decodable>(_ type: Value.Type, at url: URL) throws -> Value? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    private func legacyDefaults() -> LegacyLibrary {
        var favorites = Set(defaults.stringArray(forKey: "folio.favoritePaths") ?? [])
        let recent = defaults.stringArray(forKey: "folio.recentPaths") ?? []
        var playlists = defaults.data(forKey: "yubing.musicPlaylists")
            .flatMap { try? JSONDecoder().decode([LegacyPlaylist].self, from: $0) } ?? []
        let liked = defaults.string(forKey: "yubing.likedMusicPlaylistID").flatMap(UUID.init(uuidString:))
            ?? playlists.first { $0.name == "我喜欢" }?.id
        if let liked {
            favorites.formUnion(playlists.first { $0.id == liked }?.trackPaths ?? [])
            playlists.removeAll { $0.id == liked }
        }
        return LegacyLibrary(favorites: favorites, recent: recent, playlists: playlists)
    }
}

private struct LegacyLibrary: Decodable {
    let favorites: Set<String>
    let recent: [String]
    let playlists: [LegacyPlaylist]
}

private struct LegacyPlaylist: Decodable {
    let id: UUID
    let name: String
    let trackPaths: [String]
}

struct LegacyQueue: Decodable {
    let paths: [String]
    let currentIndex: Int
    let shuffleOrder: [Int]?
    let repeatMode: String
    let position: TimeInterval

    func snapshot(using tracks: [String: LocalMusicTrack], root: URL) -> PlaybackSnapshot? {
        var indexMap = [Int: Int]()
        var queue = [Song]()
        for (index, path) in paths.enumerated() {
            if let track = tracks[path] {
                indexMap[index] = queue.count
                queue.append(track.song(in: root))
            }
        }
        guard !queue.isEmpty else { return nil }
        let target = indexMap[currentIndex] ??
            indexMap.keys.sorted().first(where: { $0 >= currentIndex }).flatMap { indexMap[$0] } ??
            queue.count - 1
        return PlaybackSnapshot(
            queue: queue, currentIndex: target,
            progress: indexMap[currentIndex] != nil && position.isFinite ? max(0, position) : 0,
            repeatMode: repeatMode, isShuffled: shuffleOrder != nil,
            shuffledOrder: shuffleOrder?.compactMap { indexMap[$0] } ?? [], volume: 1,
            historySourceID: nil, heartModeEnabled: nil, privateRoamingEnabled: nil,
            autoplayEnabled: false, autoMixEnabled: false, queueModeIndicator: nil
        )
    }
}
