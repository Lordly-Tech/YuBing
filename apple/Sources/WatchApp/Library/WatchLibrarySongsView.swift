import SwiftUI

struct WatchLibrarySongsView: View {
    @EnvironmentObject private var coordinator: WatchPlaybackCoordinator
    @ObservedObject var api: WatchConnectivityStore
    var recent = false
    @State private var songs: [WatchSong] = []

    var body: some View {
        WatchSongList(api: api, songs: songs) {
            if let first = songs.first {
                Button {
                    Task { await coordinator.play(first, in: songs) }
                } label: {
                    Label("ui.action.play_all", systemImage: "play.fill")
                }
            } else if recent {
                Text("ui.library.no_history").foregroundStyle(.secondary)
            } else {
                if api.onWatch { WatchDownloadButton(api: api) }
                Text("ui.watch.library.empty").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(L10n.string(recent ? "ui.navigation.recently_played" : "ui.library.songs"))
        .onChange(of: api.libraryRevision, initial: true) {
            songs = recent ? api.recentSongs : api.songs
        }
    }
}

struct WatchSongList<Header: View>: View {
    @EnvironmentObject private var coordinator: WatchPlaybackCoordinator
    @ObservedObject var api: WatchConnectivityStore
    let songs: [WatchSong]
    @ViewBuilder let header: () -> Header
    @State private var pendingRemoval: WatchSong?

    var body: some View {
        List {
            header()
            ForEach(songs) { song in
                row(song)
            }
        }
        .listStyle(.plain)
        .confirmationDialog(pendingRemoval?.name ?? "", isPresented: Binding(
            get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }
        ), titleVisibility: .visible, presenting: pendingRemoval) { song in
            Button("ui.watch.remove", role: .destructive) { api.removeDownload(song.id) }
                .accessibilityIdentifier("watch-confirm-removal")
        }
    }

    private func row(_ song: WatchSong) -> some View {
        Button {
            Task { await coordinator.play(song, in: songs) }
        } label: {
            WatchSongLabel(song: song)
        }
        .accessibilityIdentifier("watch-song-\(song.id)")
        .swipeActions(edge: .leading) {
            Button { api.toggleFavorite(song.id) } label: {
                if api.isFavorite(song.id) {
                    Label("ui.watch.unfavorite", systemImage: "heart.slash")
                } else {
                    Label("ui.watch.favorite", systemImage: "heart")
                }
            }.tint(.accentColor)
        }
        .swipeActions(allowsFullSwipe: false) {
            if api.onWatch {
                Button(role: .destructive) { pendingRemoval = song } label: {
                    Label("ui.watch.remove", systemImage: "trash")
                }
            } else if api.offlineTracks[song.id] == nil {
                Button { api.requestDownloads([song.id]) } label: {
                    Label("ui.watch.download", systemImage: "arrow.down.circle")
                }.tint(.accentColor)
            }
        }
    }
}
