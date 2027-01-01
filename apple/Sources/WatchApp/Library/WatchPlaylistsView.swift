import SwiftUI

enum WatchCollectionKind: Hashable {
    case playlists, albums, artists

    var title: LocalizedStringKey {
        switch self {
        case .playlists: "ui.watch.playlists.mine"
        case .albums: "ui.watch.albums"
        case .artists: "ui.watch.artists"
        }
    }

    @MainActor func collections(_ api: WatchConnectivityStore) -> [WatchPlaylist] {
        guard self != .playlists else { return api.userPlaylists() }
        var lists: [WatchPlaylist] = []
        if self == .artists {
            var groups: [String: [WatchSong]] = [:]
            for song in api.songs {
                for artist in Set(song.artists.map(\.name)) {
                    groups[artist, default: []].append(song)
                }
            }
            for (index, name) in groups.keys.sorted().enumerated() {
                lists.append(WatchPlaylist(id: Int64(index), name: name, tracks: groups[name] ?? []))
            }
        } else {
            let albums = Dictionary(grouping: api.songs) { $0.album?.id ?? $0.id }
            for (id, tracks) in albums {
                guard let first = tracks.first else { continue }
                let name = first.album?.name ?? ""
                let sorted = tracks.sorted { lhs, rhs in
                    if (lhs.disc ?? 1) != (rhs.disc ?? 1) { return (lhs.disc ?? 1) < (rhs.disc ?? 1) }
                    if lhs.trackNumber != rhs.trackNumber { return (lhs.trackNumber ?? .max) < (rhs.trackNumber ?? .max) }
                    return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                }
                lists.append(WatchPlaylist(id: id, name: name.isEmpty ? first.name : name, tracks: sorted))
            }
        }
        return lists.sorted { a, b in
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
    }
}

struct WatchCollectionRoute: Hashable {
    let kind: WatchCollectionKind
}

struct WatchCollectionDetailRoute: Hashable {
    let kind: WatchCollectionKind
    let id: Int64
    let name: String
}

struct WatchPlaylistsView: View {

    @ObservedObject var api: WatchConnectivityStore

    var kind: WatchCollectionKind = .playlists
    @State private var collections: [WatchPlaylist] = []

    var body: some View {
        List(collections) { playlist in
            NavigationLink(value: WatchCollectionDetailRoute(kind: kind, id: playlist.id, name: playlist.name)) {
                HStack(spacing: 8) {
                    WatchArtwork(url: playlist.artworkURL) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            Image(systemName: "music.note.list")
                                .frame(
                                    maxWidth: .infinity,
                                    maxHeight: .infinity
                                )
                                .background(.quaternary)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .clipShape(.rect(cornerRadius: 8))

                    VStack(alignment: .leading, spacing: 1) {
                        Text(playlist.name).lineLimit(2)
                        Text(
                            L10n.format(
                                "ui.common.song_count",
                                playlist.trackCount
                            )
                        )
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityIdentifier("watch-collection-\(playlist.id)")
        }
        .navigationTitle(kind.title)
        .onChange(of: api.libraryRevision, initial: true) { collections = kind.collections(api) }
    }
}

struct WatchPlaylistDetailView: View {
    @EnvironmentObject private var coordinator: WatchPlaybackCoordinator
    @ObservedObject var api: WatchConnectivityStore
    let route: WatchCollectionDetailRoute
    @State private var songs: [WatchSong] = []

    var body: some View {
        WatchSongList(api: api, songs: songs) {
            Button {
                Task {
                    guard let first = songs.first else { return }
                    await coordinator.play(first, in: songs)
                }
            } label: {
                Label("ui.action.play_all", systemImage: "play.fill")
            }
            .disabled(songs.isEmpty)
            if !api.onWatch, songs.contains(where: { api.offlineTracks[$0.id] == nil }) {
                WatchDownloadButton(api: api, songs: songs)
            }
        }
        .navigationTitle(route.name)
        .onChange(of: api.libraryRevision, initial: true) {
            let current = route.kind.collections(api).first { item in
                route.kind == .artists ? item.name == route.name : item.id == route.id
            }
            songs = current?.tracks ?? []
        }
    }
}
