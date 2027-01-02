import SwiftUI

struct SearchView: View {
    @Environment(PlayerStore.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(AppSettings.self) private var settings
    @State private var query = ""
    @State private var scope: Scope = .songs
    @FocusState private var searchFocused: Bool
    @Environment(\.setTabViewBottomAccessorySuppressed) private var setBottomAccessorySuppressed
    let focusRequest: Int

    var body: some View {
        Group {
            if keywords.isEmpty {
                SearchDiscoveryView()
            } else {
                searchResults
            }
        }
        .navigationTitle("ui.navigation.search")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("ui.offline.search_prompt"))
        .searchFocused($searchFocused)
        .searchSuggestions {
            if settings.searchSuggestionsEnabled, !keywords.isEmpty {
                ForEach(suggestions, id: \.self) { suggestion in
                    Text(suggestion).searchCompletion(suggestion)
                }
            }
        }
        .searchScopes($scope, activation: .onSearchPresentation) {
            Text("ui.library.songs").tag(Scope.songs)
            Text("ui.library.albums").tag(Scope.albums)
            Text("ui.library.artists").tag(Scope.artists)
            Text("ui.library.playlists").tag(Scope.playlists)
        }
        .overlay {
            if !keywords.isEmpty && resultIsEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .onChange(of: focusRequest, initial: true) { _, request in
            if request > 0 { searchFocused = true }
        }
        .onChange(of: searchFocused) { _, focused in
            setBottomAccessorySuppressed(focused)
        }
        .onDisappear {
            setBottomAccessorySuppressed(false)
        }
    }

    private var searchResults: some View {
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
                        .tint(.accentColor)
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
    }

    private var keywords: String { normalizedLibrarySearchQuery(query) }
    private var songs: [Song] { filterMusicCollectionTracks(library.songs, query: keywords) }
    private var albums: [Album] { library.albums.filter { matches($0.name, $0.artistText) } }
    private var artists: [Artist] { library.artists.filter { matches($0.name, $0.aliases.joined(separator: " ")) } }
    private var playlists: [Playlist] { library.ownedPlaylists.filter { matches($0.name) } }

    private func matches(_ values: String...) -> Bool {
        keywords.isEmpty || values.contains { $0.localizedStandardContains(keywords) }
    }

    private var suggestions: [String] {
        let titles: [String]
        switch scope {
        case .songs: titles = songs.prefix(12).map(\.name)
        case .albums: titles = albums.prefix(12).map(\.name)
        case .artists: titles = artists.prefix(12).map(\.name)
        case .playlists: titles = playlists.prefix(12).map(\.name)
        }
        var seen = Set([keywords])
        return Array(titles.filter { seen.insert($0).inserted }.prefix(5))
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


private struct SearchDiscoveryView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func columns(for width: CGFloat) -> [GridItem] {
        let count = isPad && width >= 1_060 ? 6 : isPad && width >= 560 ? 3 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count)
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    recommendationSection
                    categories(width: proxy.size.width)
                }
                .padding(.vertical, 8)
            }
            .refreshable { await library.refreshSelectedSource() }
        }
    }

    private func categories(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("ui.search.browse_categories")
                .font(.title2.bold())

            LazyVGrid(columns: columns(for: width), spacing: 12) {
                ForEach(SearchMusicCategory.all) { category in
                    NavigationLink(value: MusicRoute.library(category.page)) {
                        SearchCategoryCard(category: category, isPad: isPad)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("search-category-\(category.id)")
                }
            }
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var recommendationSection: some View {
        let recent = library.recentSongs
        let tracks = recent.isEmpty ? library.recentlyAdded : recent
        if !tracks.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text(recent.isEmpty ? L10n.string("ui.home.recently_added") : L10n.string("ui.navigation.recently_played"))
                    .font(.title2.bold())
                    .padding(.horizontal)

                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(tracks.prefix(12)) { song in
                            Button { Task { await player.play(song, in: tracks) } } label: {
                                MediaCardView(title: song.name, subtitle: song.artistText,
                                              artworkURL: song.album?.artworkURL, artworkSize: 172)
                                    .frame(width: 172)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
            }
        }
    }
}

private struct SearchCategoryCard: View {
    let category: SearchMusicCategory
    let isPad: Bool

    var body: some View {
        Group {
            if isPad {
                card.frame(height: 108)
            } else {
                card.aspectRatio(1.55, contentMode: .fit)
            }
        }
        .clipShape(.rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    private var card: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: category.colors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(systemName: category.systemImage)
                .font(.system(size: isPad ? 48 : 60, weight: .bold))
                .foregroundStyle(.white.opacity(0.22))
                .rotationEffect(.degrees(-8))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(14)

            Text(category.localizedName)
                .font(isPad ? .headline : .title3.bold())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(14)
        }
    }
}

private struct SearchMusicCategory: Identifiable {
    let page: LibraryPage
    let systemImage: String
    let colors: [Color]

    var id: String { page.id }
    var localizedName: String { page.title }

    static let all: [SearchMusicCategory] = [
        .init(page: .localMusic, systemImage: "folder.fill", colors: [.orange, .accentColor]),
        .init(page: .albums, systemImage: "square.stack.fill", colors: [.blue, .indigo]),
        .init(page: .songs, systemImage: "heart.fill", colors: [.yellow, .orange]),
        .init(page: .artists, systemImage: "music.mic", colors: [.purple, .accentColor]),
        .init(page: .history, systemImage: "clock.fill", colors: [.teal, .blue]),
        .init(page: .playlists, systemImage: "music.note.list", colors: [.accentColor, .purple]),
    ]
}
