import Foundation
import Observation

extension Song {
    // Untagged singles have their own shelf entry, keyed by the track itself.
    nonisolated var shelfAlbumID: Int {
        guard let album, !album.name.isEmpty else { return id }
        return album.id
    }
}

@MainActor
@Observable
final class LibraryStore {
    let network = NetworkMusicStore.shared
    private(set) var localSongs: [Song] = []
    private var localAlbums: [Album] = []
    var songs: [Song] { network.selectedID == nil ? localSongs : network.songs }
    var albums: [Album] { network.selectedID == nil ? localAlbums : network.albums }
    var allSongs: [Song] { localSongs + network.allSongs }

    func refreshSelectedSource() async {
        guard let service = network.selected else { return await refresh() }
        do { try await network.refresh(service, local: localMusic) }
        catch { reportError(error) }
    }

    private(set) var recentlyAdded: [Song] = []
    private(set) var phase: LoadingPhase = .loading
    var serviceLimitNotice: ServiceImportLimit?
    private(set) var errorMessage: String?
    private var contents: Contents
    private var folderTracks = Set<Int>()
    private var localAudio: [Int: TrackAudioDetails] = [:]
    @ObservationIgnored private var aliases: [Int: Int] = [:]

    func canonicalID(_ id: Int) -> Int { aliases[id] ?? id }

    func isFolderTrack(_ id: Int) -> Bool { folderTracks.contains(id) }

    func audioDetails(for id: Int) -> TrackAudioDetails? {
        if let remote = network.track(for: id) {
            return TrackAudioDetails(format: remote.ext, info: remote.info)
        }
        return localAudio[canonicalID(id)]
    }

    // Only older library records need a probe. Never download a remote track for a badge.
    func fillMissingAudioInfo(for id: Int) async {
        let key = canonicalID(id)
        guard let details = localAudio[key], details.info?.isLossless == nil else { return }
        let generation = reloadGeneration
        guard !Task.isCancelled, let info = try? await localMusic.audioInfo(for: key),
              generation == reloadGeneration else { return }
        localAudio[key] = TrackAudioDetails(format: details.format, info: info)
    }
    @ObservationIgnored let transfers: TransferHistory
    @ObservationIgnored let localMusic: LocalMusicLibrary
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var reloadGeneration = 0

    struct Collection: Codable, Equatable {
        let id: Int
        let name: String
        var trackIDs: [Int]
        var legacyID: UUID?
    }

    private struct Contents: Codable, Equatable {
        var favorites: Set<Int> = []
        var recent: [Int] = []
        var collections: [Collection] = []
        var followedArtists: Set<Int> = []
        var savedAlbums: Set<Int> = []
    }

    private static let key = "yubing.local.library.v1"
    private static let legacyKey = "melox.local.library.v1"

    init(localMusic: LocalMusicLibrary = .shared, defaults: UserDefaults = .standard) {
        self.localMusic = localMusic
        transfers = TransferHistory(defaults: defaults)
        self.defaults = defaults
        var data = defaults.data(forKey: Self.key)
        if data == nil, let legacy = defaults.data(forKey: Self.legacyKey) {
            defaults.set(legacy, forKey: Self.key)
            defaults.removeObject(forKey: Self.legacyKey)
            data = legacy
        }
        contents = data.flatMap { try? JSONDecoder().decode(Contents.self, from: $0) } ?? Contents()
    }

    var favoriteSongs: [Song] { songs.filter { contents.favorites.contains($0.id) } }
    var recentTrackIDs: [Int] { contents.recent }
    var recentSongs: [Song] { resolve(contents.recent) }
    nonisolated static func makeAlbums(_ songs: [Song]) -> [Album] {
        let grouped = Dictionary(grouping: songs.compactMap(\.album).filter { !$0.name.isEmpty }, by: \.id)
        let tagged = grouped.values.compactMap { $0.first(where: { $0.artworkURL != nil }) ?? $0.first }
            .sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
        // Show untagged singles without inventing an album tag in the song's metadata.
        let singles = songs.compactMap { song -> Album? in
            guard song.album?.name.isEmpty != false else { return nil }
            return Album(id: song.shelfAlbumID, name: song.name, picURL: song.album?.picURL, artists: song.artists)
        }
        return tagged + singles
    }
    var artists: [Artist] {
        let grouped = Dictionary(grouping: songs.flatMap(\.artists), by: \.id)
        return grouped.values.compactMap { $0.first(where: { $0.artworkURL != nil }) ?? $0.first }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    var favoriteAlbums: [Album] { albums.filter { contents.savedAlbums.contains($0.id) } }
    var favoriteArtists: [Artist] { artists.filter { contents.followedArtists.contains($0.id) } }

    func songs(for artist: Artist) -> [Song] {
        songs.filter { $0.artists.contains(where: { $0.id == artist.id }) }
    }

    func songs(in album: Album) -> [Song] {
        songs.filter { $0.shelfAlbumID == album.id }.sorted { lhs, rhs in
            let lhsDisc = lhs.disc.flatMap(Int.init) ?? 1
            let rhsDisc = rhs.disc.flatMap(Int.init) ?? 1
            if lhsDisc != rhsDisc { return lhsDisc < rhsDisc }
            let lhsTrack = lhs.trackNumber ?? Int.max
            let rhsTrack = rhs.trackNumber ?? Int.max
            if lhsTrack != rhsTrack { return lhsTrack < rhsTrack }
            let comparison = lhs.name.localizedStandardCompare(rhs.name)
            return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
        }
    }
    // User-created and migrated playlists start at 1. Favorites share the heart state.
    static let favoritesID = 0
    var ownedPlaylists: [Playlist] {
        let tracks = favoriteSongs
        let favorites = Playlist(id: Self.favoritesID, name: L10n.string("ui.navigation.library.liked_songs"),
            coverURLString: tracks.compactMap { $0.album?.artworkURL?.absoluteString }.first,
            trackCount: tracks.count, tracks: tracks, trackIDs: tracks.map { TrackReference(id: $0.id) })
        return [favorites] + userPlaylists
    }

    var userPlaylists: [Playlist] {
        contents.collections.map { entry in
            let tracks = resolve(entry.trackIDs)
            return Playlist(id: entry.id, name: entry.name, coverURLString: tracks.first(where: { $0.album?.artworkURL != nil })?.album?.artworkURL?.absoluteString,
                            trackCount: tracks.count, tracks: tracks, trackIDs: entry.trackIDs.map(TrackReference.init(id:)))
        }
    }

    func refresh() async {
        reloadGeneration += 1
        let generation = reloadGeneration
        if localSongs.isEmpty { phase = .loading }
        do {
            let (records, aliases) = try await localMusic.librarySnapshot()
            let values = records.map { $0.song(in: localMusic.root) }
            guard generation == reloadGeneration else { return }
            self.aliases = aliases
            if !aliases.isEmpty { remapDuplicates() }
            folderTracks = Set(records.filter { $0.location != nil }.map(\.id))
            localAudio = Dictionary(records.lazy.map {
                ($0.id, TrackAudioDetails(format: $0.fileExtension, info: $0.audioInfo))
            }, uniquingKeysWith: { first, _ in first })
            localSongs = values
            localAlbums = Self.makeAlbums(values)
            recentlyAdded = records.indices.sorted {
                (records[$0].addedAt ?? .distantPast) > (records[$1].addedAt ?? .distantPast)
            }.map { values[$0] }
            phase = .loaded
        } catch {
            guard generation == reloadGeneration else { return }
            errorMessage = error.localizedDescription
            phase = .failed(error.localizedDescription)
        }
    }

    private func remapDuplicates() {
        func uniqueIDs(_ ids: [Int]) -> [Int] {
            var seen = Set<Int>()
            return ids.map { canonicalID($0) }.filter { seen.insert($0).inserted }
        }
        var updated = contents
        updated.favorites = Set(contents.favorites.map { canonicalID($0) })
        updated.savedAlbums = Set(contents.savedAlbums.map { canonicalID($0) })
        updated.recent = uniqueIDs(contents.recent)
        for index in contents.collections.indices {
            updated.collections[index].trackIDs = uniqueIDs(contents.collections[index].trackIDs)
        }
        guard updated != contents else { return }
        contents = updated
        persist()
    }

    func contains(song: Song) -> Bool { contents.favorites.contains(song.id) }
    func contains(artist: Artist) -> Bool { contents.followedArtists.contains(artist.id) }
    func contains(album: Album) -> Bool { contents.savedAlbums.contains(album.id) }
    func toggle(song: Song) { setSongLiked(song, isLiked: !contains(song: song)) }

    func setSongLiked(_ song: Song, isLiked: Bool) {
        if isLiked { contents.favorites.insert(song.id) }
        else { contents.favorites.remove(song.id) }
        persist()
    }

    func toggle(album: Album) {
        if contains(album: album) { contents.savedAlbums.remove(album.id) }
        else { contents.savedAlbums.insert(album.id) }
        persist()
    }

    func toggle(artist: Artist) {
        if contains(artist: artist) { contents.followedArtists.remove(artist.id) }
        else { contents.followedArtists.insert(artist.id) }
        persist()
    }

    func recordRecentlyPlayed(_ song: Song) {
        if contents.recent.first == song.id { return }
        contents.recent.removeAll { $0 == song.id }
        contents.recent.insert(song.id, at: 0)
        contents.recent = Array(contents.recent.prefix(150))
        persist()
    }

    func clearRecent() {
        contents.recent.removeAll()
        persist()
    }

    func canDelete(_ playlist: Playlist) -> Bool { contents.collections.contains { $0.id == playlist.id } }

    func createPlaylist(name: String, isPrivate: Bool = true) async throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let id = (contents.collections.map(\.id).max() ?? 0) + 1
        contents.collections.append(Collection(id: id, name: name, trackIDs: []))
        persist()
    }

    func deletePlaylist(_ playlist: Playlist) async throws {
        contents.collections.removeAll { $0.id == playlist.id }
        persist()
    }

    func add(song: Song, to playlist: Playlist) async throws {
        if playlist.id == Self.favoritesID { return setSongLiked(song, isLiked: true) }
        guard let index = contents.collections.firstIndex(where: { $0.id == playlist.id }) else { throw CocoaError(.fileNoSuchFile) }
        if !contents.collections[index].trackIDs.contains(song.id) { contents.collections[index].trackIDs.append(song.id) }
        persist()
    }

    func remove(song: Song, from playlist: Playlist) async throws {
        if playlist.id == Self.favoritesID { return setSongLiked(song, isLiked: false) }
        guard let index = contents.collections.firstIndex(where: { $0.id == playlist.id }) else { return }
        contents.collections[index].trackIDs.removeAll { $0 == song.id }
        persist()
    }

    func movePlaylists(from indices: IndexSet, to target: Int) {
        let selected = indices.compactMap { contents.collections.indices.contains($0) ? contents.collections[$0] : nil }
        guard selected.count == indices.count, (0...contents.collections.count).contains(target) else { return }
        for index in indices.reversed() { contents.collections.remove(at: index) }
        contents.collections.insert(contentsOf: selected, at: target - indices.count(in: 0..<target))
        persist()
    }

    func mergeMigrated(favorites: Set<Int>, recent: [Int], collections: [(UUID, String, [Int])],
                       previouslyMigrated: Set<Int>) {
        contents.favorites.formUnion(favorites)
        let previous = Set(contents.recent)
        contents.recent += recent.filter { !previous.contains($0) }
        for (legacyID, name, tracks) in collections {
            if let index = contents.collections.firstIndex(where: { $0.legacyID == legacyID }) {
                var existing = contents.collections[index].trackIDs
                var known = Set(existing)
                for (position, id) in tracks.enumerated() where !previouslyMigrated.contains(id) && known.insert(id).inserted {
                    existing.insert(id, at: min(position, existing.count))
                }
                contents.collections[index].trackIDs = existing
                continue
            }
            guard previouslyMigrated.isEmpty else { continue }
            let id = (contents.collections.map(\.id).max() ?? 0) + 1
            contents.collections.append(Collection(id: id, name: name, trackIDs: tracks, legacyID: legacyID))
        }
        persist()
    }

    func clearError() { errorMessage = nil }

    func reportError(_ error: Error) {
        guard (error as NSError).code != NSUserCancelledError, !(error is CancellationError) else { return }
        if let limit = error as? ServiceImportLimit { serviceLimitNotice = limit; return }
        errorMessage = error.localizedDescription
    }

    private func resolve(_ ids: [Int]) -> [Song] {
        let tracks = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { tracks[$0] }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(contents) { defaults.set(data, forKey: Self.key) }
    }
}
