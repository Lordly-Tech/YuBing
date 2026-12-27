import SwiftUI

struct ArtistDetailView: View {
    let id: Int

    @Environment(PlayerStore.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var assets: ArtworkDetailAssets?
    @State private var showsArtistInfo = false

    private var artist: Artist? { library.artists.first { $0.id == id } }
    private var songs: [Song] { artist.map(library.songs(for:)) ?? [] }
    private var artwork: URL? { artist?.artworkURL }
    private var palette: ArtworkDetailPalette { assets?.palette ?? .fallback(prefersDarkAppearance: systemColorScheme == .dark) }
    private var isPlayingArtist: Bool { player.isPlaying && songs.contains { $0.id == player.currentSong?.id } }

    var body: some View {
        Group {
            if let artist {
                ZStack {
                    MusicCollectionArtworkBackdrop(blurredArtworkImage: assets?.blurredBackdropImage, palette: palette)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 22) {
                            ArtistDetailHeroView(
                                artist: artist, heroArtworkURL: artwork, palette: palette, songs: songs,
                                isFollowed: library.contains(artist: artist), isChangingFollowState: false,
                                canFollow: true, isPlayingArtist: isPlayingArtist,
                                onShowInfo: { showsArtistInfo = true },
                                onPlay: {
                                    if isPlayingArtist { player.togglePlayback() }
                                    else { Task { await player.playAll(songs, sourceID: artist.id) } }
                                },
                                onToggleFollow: { library.toggle(artist: artist) }
                            )
                            ArtistTopSongsSection(artist: artist, songs: songs, palette: palette,
                                                  blurredBackdropImage: assets?.blurredBackdropImage, horizontalPadding: 16)
                            artistAlbums
                        }
                        .padding(.bottom, 32)
                    }
                    .scrollIndicators(.hidden)
                    .refreshable { await library.refreshSelectedSource() }
                    .ignoresSafeArea(.container, edges: .top)
                }
                .sheet(isPresented: $showsArtistInfo) {
                    NavigationStack {
                        List {
                            LabeledContent("ui.common.artist", value: artist.name)
                            LabeledContent("ui.library.songs", value: songs.count.formatted())
                            LabeledContent("ui.library.albums", value: albums.count.formatted())
                        }
                        .navigationTitle("ui.artist.info.title")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("ui.common.ok") { showsArtistInfo = false }
                            }
                        }
                    }
                    .presentationDetents([.medium])
                }
            } else {
                ContentUnavailableView("ui.library.artists", systemImage: "music.mic")
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(palette.colorScheme, for: .navigationBar, .tabBar)
        .environment(\.colorScheme, palette.colorScheme)
        .task(id: artwork) {
            let loaded = await ArtworkAccentColorProvider.shared.detailAssets(for: artwork,
                fallbackPrefersDarkAppearance: systemColorScheme == .dark)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { assets = loaded }
        }
    }

    private var albums: [Album] {
        let ids = Set(songs.compactMap { $0.album?.id })
        return library.albums.filter { ids.contains($0.id) }
    }

    @ViewBuilder
    private var artistAlbums: some View {
        if !albums.isEmpty {
            Text("ui.library.albums")
                .font(.title2.weight(.bold))
                .padding(.horizontal, 16)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(albums) { album in
                        NavigationLink(value: MusicRoute.album(album)) {
                            MediaCardView(title: album.name, subtitle: album.artistText, artworkURL: album.artworkURL)
                                .frame(width: 160)
                        }
                        .buttonStyle(.plain)
                        .musicMatchedTransitionSource(for: .album(album))
                    }
                }
                .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
        }
    }
}
