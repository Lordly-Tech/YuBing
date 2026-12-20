import SwiftUI

struct PlaylistDetailView: View {
    let playlist: PlaylistRouteContext

    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.setMusicCollectionDetailPresented) private var setDetailPresented
    @State private var detailPresentationID = UUID()
    @State private var assets: ArtworkDetailAssets?
    @State private var searchQuery = ""
    @State private var trackLocator = MusicCollectionTrackLocator()

    init(playlist: PlaylistRouteContext) {
        self.playlist = playlist
        _assets = State(initialValue: ArtworkAccentColorProvider.cachedDetailAssets(for: playlist.playlistSummary.artworkURL))
    }

    private var displayed: Playlist { library.ownedPlaylists.first { $0.id == playlist.id } ?? playlist.playlistSummary }
    private var palette: ArtworkDetailPalette { assets?.palette ?? .fallback(prefersDarkAppearance: systemColorScheme == .dark) }

    var body: some View {
        ScrollViewReader { proxy in
            MusicCollectionDetailLayoutView(palette: palette, blurredBackdropImage: assets?.blurredBackdropImage,
                                            onRefresh: { await library.refresh() }) {
                StandardMusicCollectionDetailHero(
                    artworkURL: displayed.artworkURL, title: displayed.name, subtitle: L10n.string("ui.offline.local_playlist"),
                    metadataText: L10n.format("ui.common.song_count", displayed.trackCount),
                    descriptionText: displayed.playlistDescription,
                    tracks: displayed.tracks, sourceID: displayed.id,
                    isSaved: false, showsSave: false, onToggleSaved: {}
                )
            } tracks: {
                PlaylistTrackList(
                    tracks: displayed.tracks, searchQuery: searchQuery, sourceID: displayed.id,
                    albumArtworkURL: nil,
                    onRemoveSong: { song in
                        Task { try? await library.remove(song: song, from: displayed) }
                    },
                    highlightedSongID: trackLocator.highlightedSongID
                )
            }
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
            if let current = player.currentSong, displayed.tracks.contains(where: { $0.id == current.id }) {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("ui.offline.locate_song", systemImage: "scope") {
                        searchQuery = ""
                        trackLocator.locate(current.id)
                    }
                }
            }
        }
        .environment(\.colorScheme, palette.colorScheme)
        .onAppear { setDetailPresented(detailPresentationID, true) }
        .onDisappear { setDetailPresented(detailPresentationID, false) }
        .task(id: displayed.artworkURL) {
            let loaded = await ArtworkAccentColorProvider.shared.detailAssets(for: displayed.artworkURL,
                fallbackPrefersDarkAppearance: systemColorScheme == .dark)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { assets = loaded }
        }
    }
}
