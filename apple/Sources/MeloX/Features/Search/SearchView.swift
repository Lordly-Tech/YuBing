import SwiftUI

struct SearchView: View {
    @Environment(PlayerStore.self) private var player
    @Environment(LibraryStore.self) private var library
    @State private var query = ""
    @State private var scope: Scope = .songs
    @FocusState private var searchFocused: Bool
    let focusRequest: Int

    var body: some View {
        List {
            switch scope {
            case .songs:
                ForEach(songs) { song in
                    Button {
                        if player.currentSong?.id == song.id {
                            player.togglePlayback()
                        } else {
                            Task { await player.play(song, in: songs) }
                        }
                    } label: {
                        TrackRowView(song: song, showsArtwork: true)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        Button { library.toggle(song: song) } label: {
                            Label(library.contains(song: song) ? L10n.string("ui.common.unfavorite") : L10n.string("ui.common.favorite"),
                                  systemImage: library.contains(song: song) ? "heart.slash" : "heart")
                        }
                        .tint(.pink)
                    }
                }
            case .albums:
                ForEach(albums) { album in
                    NavigationLink(value: MusicRoute.album(album)) {
                        SearchMediaRow(title: album.markedName, subtitle: album.artistText, artworkURL: album.artworkURL, circular: false)
                    }
                    .musicMatchedTransitionSource(for: .album(album))
                }
            case .artists:
                ForEach(artists) { artist in
                    NavigationLink(value: MusicRoute.artist(artist.id)) {
                        SearchMediaRow(title: artist.name, subtitle: artist.aliases.first, artworkURL: artist.artworkURL, circular: true)
                    }
                    .musicMatchedTransitionSource(for: .artist(artist.id))
                }
            case .playlists:
                ForEach(playlists) { playlist in
                    NavigationLink(value: MusicRoute.playlist(playlist)) {
                        SearchMediaRow(title: playlist.name, subtitle: L10n.format("ui.common.song_count", playlist.trackCount), artworkURL: playlist.artworkURL, circular: false)
                    }
                    .musicMatchedTransitionSource(for: .playlist(playlist))
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("ui.navigation.search")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("ui.offline.search_prompt"))
        .searchFocused($searchFocused)
        .searchScopes($scope, activation: .onSearchPresentation) {
            Text("ui.library.songs").tag(Scope.songs)
            Text("ui.library.albums").tag(Scope.albums)
            Text("ui.library.artists").tag(Scope.artists)
            Text("ui.library.playlists").tag(Scope.playlists)
        }
        .overlay {
            if keywords.isEmpty && library.songs.isEmpty {
                ContentUnavailableView("ui.navigation.search", systemImage: "magnifyingglass", description: Text("ui.offline.search_empty"))
            } else if !keywords.isEmpty && resultIsEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .onChange(of: focusRequest, initial: true) { _, request in
            if request > 0 { searchFocused = true }
        }
    }

    private var keywords: String { normalizedLibrarySearchQuery(query) }
    private var songs: [Song] { filterMusicCollectionTracks(library.songs, query: keywords) }
    private var albums: [Album] { library.albums.filter { matches($0.name, $0.artistText) } }
    private var artists: [Artist] { library.artists.filter { matches($0.name, $0.aliases.joined(separator: " ")) } }
    private var playlists: [Playlist] { library.ownedPlaylists.filter { matches($0.name) } }

    private func matches(_ values: String...) -> Bool {
        keywords.isEmpty || values.contains { $0.localizedStandardContains(keywords) }
    }

    private var resultIsEmpty: Bool {
        switch scope {
        case .songs: songs.isEmpty
        case .albums: albums.isEmpty
        case .artists: artists.isEmpty
        case .playlists: playlists.isEmpty
        }
    }

    private enum Scope: Hashable { case songs, albums, artists, playlists }
}

func normalizedLibrarySearchQuery(_ query: String) -> String {
    query.trimmingCharacters(in: .whitespacesAndNewlines)
}

private struct SearchMediaRow: View {
    let title: String
    let subtitle: String?
    let artworkURL: URL?
    let circular: Bool

    var body: some View {
        HStack(spacing: 12) {
            ArtworkImage(url: artworkURL, cornerRadius: circular ? 1_000 : 7)
                .frame(width: 54, height: 54)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

