import SwiftUI

enum WatchCollectionKind {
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

struct WatchPlaylistsView: View {

    @ObservedObject var api: WatchConnectivityStore

    var kind: WatchCollectionKind = .playlists
    @State private var phase: WatchPagePhase<[WatchPlaylist]> = .idle

    var body: some View {
        Group {
            switch phase {
            case .idle, .loading:
                ProgressView("ui.watch.playlists.loading")
            case .failed(let message):
                ContentUnavailableView(
                    "ui.watch.playlists.load_failed",
                    systemImage: "music.note.list",
                    description: Text(message)
                )
            case .loaded(let playlists):
                List(playlists) { playlist in
                    NavigationLink {
                        WatchPlaylistDetailView(
                            api: api,
                            playlist: playlist, kind: kind
                        )
                    } label: {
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
                }
            }
        }
        .navigationTitle(kind.title)
        .task(id: api.libraryRevision) {
            await load()
        }
    }

    private func load() async {
        phase = .loaded(kind.collections(api))
    }
}

private struct WatchPlaylistDetailView: View {
    @EnvironmentObject private var coordinator: WatchPlaybackCoordinator

    @ObservedObject var api: WatchConnectivityStore
    let playlist: WatchPlaylist
    let kind: WatchCollectionKind

    @State private var phase: WatchPagePhase<[WatchSong]> = .idle

    var body: some View {
        Group {
            switch phase {
            case .idle, .loading:
                ProgressView("ui.watch.playlists.songs_loading")
            case .failed(let message):
                ContentUnavailableView(
                    "ui.watch.playlists.load_failed",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
            case .loaded(let songs):
                List {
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
                    ForEach(songs) { song in
                        Button {
                            Task {
                                await coordinator.play(song, in: songs)
                            }
                        } label: {
                            WatchSongLabel(song: song)
                        }
                    }
                }
            }
        }
        .navigationTitle(playlist.name)
        .task(id: api.libraryRevision) {
            let current = kind.collections(api).first { item in
                kind == .artists ? item.name == playlist.name : item.id == playlist.id
            }
            phase = .loaded(current?.tracks ?? [])
        }
    }
}
