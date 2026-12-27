import SwiftUI

struct LibrarySongsView: View {
    let searchQuery: String
    var favoritesOnly = true

    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player

    @Environment(PhoneWatchSyncService.self) private var watchSync
    @State private var editing: Song?
    @State private var showingHistory = false

    var body: some View {
        let displayedSongs = filteredSongs
        List {
            if !displayedSongs.isEmpty {
                Button {
                    Task { await player.playAll(displayedSongs) }
                } label: {
                    Label(
                        isSearching
                            ? L10n.string("ui.common.play_search_results")
                            : L10n.string("ui.common.play_all"),
                        systemImage: "play.fill"
                    )
                }
            }

            ForEach(displayedSongs) { song in
                Button {
                    Task { await player.play(song, in: displayedSongs) }
                } label: {
                    TrackRowView(song: song, showsArtwork: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("\(favoritesOnly ? "favorite" : "network")-track-\(song.name)")
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    if !ServiceTrack.isRemote(song.id) {
                        Button("ui.transfer.watch", systemImage: "applewatch") {
                            watchSync.syncOffline(trackIDs: [song.id])
                            showingHistory = true
                        }.tint(.accentColor)
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if !ServiceTrack.isRemote(song.id) {
                        Button("ui.metadata.edit", systemImage: "pencil") { editing = song }.tint(.accentColor)
                    }
                    if library.contains(song: song) {
                        Button(role: .destructive) { library.toggle(song: song) } label: {
                            Label("ui.common.unfavorite", systemImage: "heart.slash")
                        }
                    } else {
                        Button("ui.common.favorite", systemImage: "heart") { library.toggle(song: song) }.tint(.accentColor)
                    }
                }
            }
        }
        .listStyle(.plain)
        .sheet(item: $editing) { SongMetadataEditor(song: $0) }
        .sheet(isPresented: $showingHistory) { TransferHistorySheet() }
        .refreshable {
            await library.refreshSelectedSource()
        }
        .overlay {
            if displayedSongs.isEmpty {
                if isSearching {
                    ContentUnavailableView.search(
                        text: normalizedSearchQuery
                    )
                } else if !favoritesOnly {
                    ContentUnavailableView("ui.songs.empty", systemImage: "music.note.list")
                } else {
                    ContentUnavailableView(
                        "ui.library.no_favorite_songs",
                        systemImage: "heart"
                    )
                }
            }
        }
    }

    private var normalizedSearchQuery: String {
        normalizedLibrarySearchQuery(searchQuery)
    }

    private var isSearching: Bool {
        !normalizedSearchQuery.isEmpty
    }

    private var filteredSongs: [Song] {
        filterMusicCollectionTracks(
            favoritesOnly ? library.favoriteSongs : library.songs,
            query: normalizedSearchQuery
        )
    }
}
