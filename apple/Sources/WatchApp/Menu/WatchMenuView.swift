import SwiftUI

struct WatchMenuView: View {
    @EnvironmentObject private var coordinator: WatchPlaybackCoordinator
    @EnvironmentObject private var connectivity: WatchConnectivityStore

    let api: WatchConnectivityStore

    var body: some View {
        List {
            Section("ui.settings.playback.section.playback") {
                NavigationLink {
                    WatchDailySongsView(api: api, daily: false)
                } label: {
                    Label(connectivity.onWatch ? "ui.watch.offline" : "ui.watch.phoneLibrary",
                          systemImage: "music.note")
                }
                .accessibilityIdentifier("watch-library")
                NavigationLink {
                    WatchQueueView()
                        .navigationTitle("ui.player.queue")
                } label: {
                    Label("ui.player.queue", systemImage: "list.bullet")
                }

                Button {
                    coordinator.toggleShuffle()
                } label: {
                    Label(
                        coordinator.isShuffled
                            ? L10n.string("ui.player.shuffle_off")
                            : L10n.string("ui.player.shuffle_on"),
                        systemImage: "shuffle"
                    )
                }

                Button {
                    coordinator.cycleRepeatMode()
                } label: {
                    Label(
                        repeatTitle,
                        systemImage: coordinator.repeatMode == .one
                            ? "repeat.1"
                            : "repeat"
                    )
                }
            }

            Section("ui.watch.menu.discover") {
                NavigationLink {
                    WatchSearchView(api: api)
                } label: {
                    Label("ui.navigation.search", systemImage: "magnifyingglass")
                }

                NavigationLink {
                    WatchDailySongsView(api: api)
                } label: {
                    Label("ui.home.action.daily_songs", systemImage: "calendar")
                }

                NavigationLink {
                    WatchPlaylistsView(api: api, kind: .albums)
                } label: {
                    Label("ui.watch.albums", systemImage: "square.stack")
                }
                NavigationLink {
                    WatchPlaylistsView(api: api, kind: .artists)
                } label: {
                    Label("ui.watch.artists", systemImage: "music.mic")
                }
                NavigationLink {
                    WatchPlaylistsView(api: api)
                } label: {
                    Label("ui.watch.playlists.mine", systemImage: "music.note.list")
                }
            }

            Section("ui.watch.device") {
                Button {
                    coordinator.switchDevice()
                } label: {
                    Label(connectivity.onWatch ? "ui.watch.phone" : "ui.watch.offline",
                          systemImage: connectivity.onWatch ? "iphone" : "applewatch")
                }
                .accessibilityIdentifier("watch-device")

                NavigationLink {
                    WatchSettingsView()
                } label: {
                    Label("ui.watch.settings.title", systemImage: "gearshape")
                }

                Button {
                    connectivity.requestDownloads()
                } label: {
                    Label(
                        "ui.watch.account.import_iphone",
                        systemImage: "arrow.triangle.2.circlepath"
                    )
                }
                .disabled(!connectivity.canSync)
            }
        }
        .navigationTitle("鱼饼")
    }

    private var repeatTitle: String {
        switch coordinator.repeatMode {
        case .off: L10n.format("ui.watch.repeat.menu", L10n.string("ui.common.off"))
        case .all: L10n.format("ui.watch.repeat.menu", L10n.string("ui.watch.repeat.list"))
        case .one: L10n.format("ui.watch.repeat.menu", L10n.string("ui.watch.repeat.song"))
        }
    }
}
