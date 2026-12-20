import SwiftUI
import UIKit

struct HomeView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openMusicRoute) private var openRoute
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player

    static func recentlyAddedDestination(for song: Song) -> MusicRoute {
        if let album = song.album {
            return .album(album)
        }
        return .song(song)
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = MusicShelfLayout(containerWidth: proxy.size.width)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    HomeQuickActionsView { openRoute(.library($0.page)) }
                    if library.songs.isEmpty, library.phase == .loaded {
                        ContentUnavailableView {
                            Label("ui.local_music.add", systemImage: "music.note")
                        } description: {
                            Text("ui.local_music.empty")
                        } actions: {
                            Button("ui.local_music.title") { openRoute(.library(.localMusic)) }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    songShelf("ui.navigation.recently_played", songs: library.recentSongs, layout: layout)
                    songShelf(
                        "ui.home.recently_added",
                        songs: library.recentlyAdded,
                        layout: layout,
                        opensAlbum: true
                    )
                    if !library.albums.isEmpty {
                        shelf(title: "ui.common.albums", layout: layout) {
                            ForEach(library.albums.prefix(12)) { album in
                                let route = MusicRoute.album(album)
                                Button { openRoute(route) } label: {
                                    MediaCardView(title: album.name, subtitle: album.artistText,
                                                  artworkURL: album.artworkURL,
                                                  artworkSize: layout.artworkSize(compact: 166))
                                }
                                .frame(width: layout.artworkSize(compact: 166))
                                .buttonStyle(.plain)
                                .musicMatchedTransitionSource(for: route)
                            }
                        }
                    }
                    if !library.ownedPlaylists.isEmpty {
                        shelf(title: "ui.common.playlists", layout: layout) {
                            ForEach(library.ownedPlaylists.prefix(12)) { playlist in
                                let route = MusicRoute.playlist(playlist)
                                Button { openRoute(route) } label: { HomePlaylistCard(playlist: playlist) }
                                    .buttonStyle(.plain)
                                    .musicMatchedTransitionSource(for: route)
                            }
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            .accessibilityIdentifier("home-scroll-view")
            .environment(\.musicShelfLayout, layout)
            .refreshable { await library.refresh() }
        }
        .navigationTitle("ui.navigation.home")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(Color(uiColor: .systemBackground), for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(colorScheme, for: .tabBar)
    }

    @ViewBuilder
    private func songShelf(
        _ title: LocalizedStringKey,
        songs: [Song],
        layout: MusicShelfLayout,
        opensAlbum: Bool = false
    ) -> some View {
        if !songs.isEmpty {
            shelf(title: title, layout: layout) {
                ForEach(songs.prefix(12)) { song in
                    Button {
                        if opensAlbum {
                            openRoute(Self.recentlyAddedDestination(for: song))
                        } else {
                            Task { await player.play(song, in: songs) }
                        }
                    } label: {
                        MediaCardView(title: song.name, subtitle: song.artistText,
                                      artworkURL: song.album?.artworkURL,
                                      artworkSize: layout.artworkSize(compact: 166))
                    }
                    .frame(width: layout.artworkSize(compact: 166))
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(
                        opensAlbum ? "home-recently-added-song-\(song.id)" : "home-recently-played-song-\(song.id)"
                    )
                }
            }
        }
    }

    private func shelf<Content: View>(title: LocalizedStringKey, layout: MusicShelfLayout,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.bold()).padding(.horizontal, layout.horizontalPadding)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: layout.spacing) { content() }
                    .scrollTargetLayout()
            }
            .contentMargins(.horizontal, layout.horizontalPadding, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
        }
    }
}
