import SwiftUI

struct WatchMenuView: View {
    @EnvironmentObject private var coordinator: WatchPlaybackCoordinator
    @EnvironmentObject private var connectivity: WatchConnectivityStore

    let api: WatchConnectivityStore
    @State private var showsTimer = false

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
                .accessibilityIdentifier("watch-shuffle")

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
                .accessibilityIdentifier("watch-repeat")
                if connectivity.onWatch {
                    Button { showsTimer = true } label: {
                        Label(coordinator.standalone.sleepTimer.isActive ? "ui.sleep_timer.active" : "ui.sleep_timer.title",
                              systemImage: "moon.zzz")
                    }
                    .accessibilityIdentifier("watch-timer")
                }
            }

            Section("ui.watch.menu.discover") {
                NavigationLink {
                    WatchSearchView(api: api)
                } label: {
                    Label("ui.navigation.search", systemImage: "magnifyingglass")
                }
                .accessibilityIdentifier("watch-search")

                NavigationLink {
                    WatchDailySongsView(api: api)
                } label: {
                    Label("ui.home.action.daily_songs", systemImage: "calendar")
                }
                .accessibilityIdentifier("watch-daily")

                NavigationLink {
                    WatchPlaylistsView(api: api, kind: .albums)
                } label: {
                    Label("ui.watch.albums", systemImage: "square.stack")
                }
                .accessibilityIdentifier("watch-albums")
                NavigationLink {
                    WatchPlaylistsView(api: api, kind: .artists)
                } label: {
                    Label("ui.watch.artists", systemImage: "music.mic")
                }
                .accessibilityIdentifier("watch-artists")
                NavigationLink {
                    WatchPlaylistsView(api: api)
                } label: {
                    Label("ui.watch.playlists.mine", systemImage: "music.note.list")
                }
                .accessibilityIdentifier("watch-playlists")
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
                .accessibilityIdentifier("watch-settings")

                WatchDownloadButton(api: api)
            }
        }
        .navigationTitle("鱼饼")
        .sheet(isPresented: $showsTimer) { PlaybackSleepTimerSheet() }
    }

    private var repeatTitle: String {
        switch coordinator.repeatMode {
        case .off: L10n.format("ui.watch.repeat.menu", L10n.string("ui.common.off"))
        case .all: L10n.format("ui.watch.repeat.menu", L10n.string("ui.watch.repeat.list"))
        case .one: L10n.format("ui.watch.repeat.menu", L10n.string("ui.watch.repeat.song"))
        }
    }
}


struct WatchDownloadButton: View {
    @ObservedObject var api: WatchConnectivityStore
    var songs: [WatchSong]? = nil
    @State private var pending: [Int64] = []

    var body: some View {
        Button {
            let ids = api.missingDownloads(songs?.map(\.id))
            if ids.count == 1 { api.requestDownloads(ids) }
            else { pending = ids }
        } label: {
            Label(songs == nil ? "ui.watch.account.import_iphone" : "ui.watch.download", systemImage: "arrow.down.circle")
        }
        .disabled(songs == nil && !api.canSync)
        .confirmationDialog(
            L10n.format("ui.common.song_count", pending.count),
            isPresented: Binding(get: { !pending.isEmpty }, set: { if !$0 { pending = [] } }),
            titleVisibility: .visible, presenting: pending
        ) { ids in
            Button("ui.watch.download") { api.requestDownloads(ids) }
        }
    }
}
