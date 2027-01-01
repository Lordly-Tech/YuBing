import SwiftUI

struct WatchPlaylistsView: View {

    @ObservedObject var api: WatchConnectivityStore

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
                            playlist: playlist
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
        .navigationTitle("ui.watch.playlists.mine")
        .task(id: api.libraryRevision) {
            await load()
        }
    }

    private func load() async {
        phase = .loaded(api.userPlaylists())
    }
}

private struct WatchPlaylistDetailView: View {
    @EnvironmentObject private var coordinator: WatchPlaybackCoordinator

    @ObservedObject var api: WatchConnectivityStore
    let playlist: WatchPlaylist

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
            phase = .loaded(api.userPlaylists().first { $0.id == playlist.id }?.tracks ?? [])
        }
    }
}
