import SwiftUI

private enum WatchPlayerPage: Hashable {
    case queue
    case nowPlaying
    case lyrics
}

struct WatchRootView: View {
    @EnvironmentObject private var coordinator: WatchPlaybackCoordinator
    @State private var path = NavigationPath()
    @State private var selectedPage = WatchPlayerPage.nowPlaying

    @ObservedObject var api: WatchConnectivityStore

    var body: some View {
        NavigationStack(path: $path) {
            TabView(selection: $selectedPage) {
                artworkBackedPage {
                    WatchQueueView()
                }
                    .tag(WatchPlayerPage.queue)

                artworkBackedPage {
                    WatchNowPlayingView(isActive: selectedPage == .nowPlaying && path.isEmpty)
                }
                    .tag(WatchPlayerPage.nowPlaying)

                artworkBackedPage {
                    WatchLyricsPage(
                        isActive: selectedPage == .lyrics
                    )
                }
                    .tag(WatchPlayerPage.lyrics)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .navigationDestination(for: String.self) { _ in WatchMenuView(api: api) }
            .navigationDestination(for: WatchCollectionRoute.self) { WatchPlaylistsView(api: api, kind: $0.kind) }
            .navigationDestination(for: WatchCollectionDetailRoute.self) { WatchPlaylistDetailView(api: api, route: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink(value: "menu") {
                        WatchCircularControlLabel(
                            systemImage: "list.bullet",
                            size: topControlSize,
                            iconScale: 0.46
                        )
                    }
                    .buttonStyle(.plain)
                    .tint(.white)
                    .accessibilityLabel("ui.watch.menu.open")
                    .accessibilityIdentifier("watch-menu")
                }
            }
        }
        .onChange(of: coordinator.selection) {
            path = NavigationPath()
            selectedPage = .nowPlaying
        }
        .alert("鱼饼", isPresented: Binding(
            get: { api.message != nil || coordinator.errorMessage != nil },
            set: { if !$0 { api.message = nil; coordinator.standalone.clearError() } }
        )) { Button("OK") {} } message: {
            Text(api.message ?? coordinator.errorMessage ?? "")
        }
        .toolbarBackground(.hidden, for: .navigationBar)
    }

    private func artworkBackedPage<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        ZStack {
            WatchNowPlayingBackground(
                artworkURL: coordinator.song?.album?.artworkURL
            )
            .ignoresSafeArea()

            content()
        }
    }

    private var topControlSize: CGFloat {
        34
    }
}
