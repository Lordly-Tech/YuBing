import SwiftUI

struct AlbumDetailView: View {
    let context: AlbumRouteContext

    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.setMusicCollectionDetailPresented) private var setDetailPresented
    @State private var detailPresentationID = UUID()
    @State private var assets: ArtworkDetailAssets?
    @State private var searchQuery = ""
    @State private var trackLocator = MusicCollectionTrackLocator()

    init(context: AlbumRouteContext) {
        self.context = context
        _assets = State(initialValue: ArtworkAccentColorProvider.cachedDetailAssets(for: context.albumSummary.artworkURL))
    }

    private var album: Album { library.albums.first { $0.id == context.id } ?? context.albumSummary }
    private var songs: [Song] { library.songs(in: album) }
    private var palette: ArtworkDetailPalette { assets?.palette ?? .fallback(prefersDarkAppearance: systemColorScheme == .dark) }

    var body: some View {
        ScrollViewReader { proxy in
            AlbumDetailContent(
                album: album, songs: songs, palette: palette,
                blurredBackdropImage: assets?.blurredBackdropImage,
                searchQuery: searchQuery, isSubscribed: library.contains(album: album),
                onToggleSubscription: { library.toggle(album: album) },
                onRefresh: { await library.refresh() },
                highlightedSongID: trackLocator.highlightedSongID
            )
            .task(id: trackLocator.request) {
                await trackLocator.scroll(using: proxy, reduceMotion: reduceMotion)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchQuery, placement: .navigationBarDrawer(displayMode: .automatic), prompt: Text("ui.album.search_prompt"))
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(palette.colorScheme, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if let current = player.currentSong, songs.contains(where: { $0.id == current.id }) {
                        Button("ui.offline.locate_song", systemImage: "scope") {
                            searchQuery = ""
                            trackLocator.locate(current.id)
                        }
                    }
                    Button(L10n.string(library.contains(album: album) ? "ui.common.unfavorite" : "ui.common.favorite"),
                           systemImage: library.contains(album: album) ? "heart.slash" : "heart") {
                        library.toggle(album: album)
                    }
                } label: { MusicToolbarSymbol(systemName: "ellipsis") }
            }
        }
        .environment(\.colorScheme, palette.colorScheme)
        .onAppear { setDetailPresented(detailPresentationID, true) }
        .onDisappear { setDetailPresented(detailPresentationID, false) }
        .task(id: album.artworkURL) {
            let loaded = await ArtworkAccentColorProvider.shared.detailAssets(for: album.artworkURL,
                fallbackPrefersDarkAppearance: systemColorScheme == .dark)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { assets = loaded }
        }
    }
}
