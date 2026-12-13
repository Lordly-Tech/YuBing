import SwiftUI

struct HomeView: View {
    @Environment(\.openMusicRoute) private var openRoute
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player

    var body: some View {
        GeometryReader { proxy in
            let layout = MusicShelfLayout(containerWidth: proxy.size.width)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    HomeQuickActionsView { openRoute(.library($0.page)) }
                    if !library.recentSongs.isEmpty {
                        shelf(title: "ui.navigation.recently_played", layout: layout) {
                            ForEach(library.recentSongs.prefix(12)) { song in
                                Button {
                                    Task { await player.play(song, in: library.recentSongs) }
                                } label: {
                                    MediaCardView(title: song.name, subtitle: song.artistText,
                                                  artworkURL: song.album?.artworkURL,
                                                  artworkSize: layout.artworkSize(compact: 166))
                                }
                                .frame(width: layout.artworkSize(compact: 166))
                                .buttonStyle(.plain)
                            }
                        }
                    }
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
            .environment(\.musicShelfLayout, layout)
            .refreshable { await library.refresh(force: true) }
        }
        .navigationTitle("ui.navigation.home")
        .navigationBarTitleDisplayMode(.large)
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
