import SwiftUI

struct WatchDailySongsView: View {
    @EnvironmentObject private var coordinator: WatchPlaybackCoordinator

    @ObservedObject var api: WatchConnectivityStore
    var daily = true

    @State private var phase: WatchPagePhase<[WatchSong]> = .idle

    @State private var pendingRemoval: WatchSong?

    var body: some View {
        Group {
            switch phase {
            case .idle, .loading:
                ProgressView("ui.common.loading")
            case .failed(let message):
                ContentUnavailableView(
                    "ui.watch.daily.load_failed",
                    systemImage: "calendar.badge.exclamationmark",
                    description: Text(message)
                )
            case .loaded(let songs):
                List {
                    if songs.isEmpty {
                        if api.onWatch {
                            Button { api.requestDownloads() } label: {
                                Label("ui.watch.account.import_iphone", systemImage: "arrow.down.circle")
                            }.disabled(!api.canSync)
                        }
                        Text("ui.watch.library.empty").foregroundStyle(.secondary)
                    } else {
                        Button {
                            Task {
                                guard let first = songs.first else { return }
                                await coordinator.play(first, in: songs)
                            }
                        } label: {
                            Label("ui.action.play_all", systemImage: "play.fill")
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
                        .accessibilityIdentifier("watch-song-\(song.id)")
                        .swipeActions(edge: .leading) {
                            Button { api.toggleFavorite(song.id) } label: {
                                Image(systemName: api.isFavorite(song.id) ? "heart.slash" : "heart")
                            }.tint(.accentColor)
                        }
                        .swipeActions(allowsFullSwipe: false) {
                            if api.onWatch {
                                Button(role: .destructive) { pendingRemoval = song } label: {
                                    Label("ui.watch.remove", systemImage: "trash")
                                }
                            }
                            if !api.onWatch, api.offlineTracks[song.id] == nil {
                                Button { api.requestDownloads([song.id]) } label: {
                                    Image(systemName: "arrow.down.circle")
                                }.tint(.accentColor)
                            }
                        }
                    }
                }
            }
        }
        .confirmationDialog(pendingRemoval?.name ?? "", isPresented: Binding(
            get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }
        ), titleVisibility: .visible, presenting: pendingRemoval) { song in
            Button("ui.watch.remove", role: .destructive) { api.removeDownload(song.id) }
        }
        .navigationTitle(L10n.string(daily ? "ui.watch.daily.title" : api.onWatch ? "ui.watch.offline" : "ui.watch.phoneLibrary"))
        .task(id: api.libraryRevision) {
            await load()
        }
    }

    private func load() async {
        phase = .loaded(daily ? api.dailySongs() : api.songs)
    }
}
