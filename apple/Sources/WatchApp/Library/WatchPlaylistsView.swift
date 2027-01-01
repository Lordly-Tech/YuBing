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
        let groups = Dictionary(grouping: api.songs) { song -> String in
            if self == .artists { return song.artistText }
            if let album = song.album?.name, !album.isEmpty { return album }
            return song.name
        }
        return groups.compactMap { name, songs -> WatchPlaylist? in
            guard let first = songs.first else { return nil }
            let sorted = songs.sorted { ($0.trackNumber ?? .max) < ($1.trackNumber ?? .max) }
            return WatchPlaylist(id: first.id, name: name, tracks: sorted)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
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
                        Button { api.requestDownloads(songs.map(\.id)) } label: {
                            Label("ui.watch.download", systemImage: "arrow.down.circle")
                        }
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
                kind == .playlists ? item.id == playlist.id : item.name == playlist.name
            }
            phase = .loaded(current?.tracks ?? [])
        }
    }
}
