import SwiftUI

@main
struct YuBingWatchApp: App {
    @AppStorage(AppLanguage.storageKey)
    private var appLanguage: AppLanguage = .system

    @StateObject private var connectivity: WatchConnectivityStore
    @StateObject private var playback: WatchPlaybackStore
    @StateObject private var coordinator: WatchPlaybackCoordinator
    @StateObject private var lyrics: WatchLyricsStore

    private let api: WatchConnectivityStore

    init() {
        AppLanguage.migrateIfNeeded()
        WatchPreferenceDefaults.migrateFromLegacyKeysIfNeeded()
        WatchPreferenceDefaults.register()
        L10n.activate(AppLanguage.selected)

        let api = WatchConnectivityStore()
        let connectivity = api
        let playback = WatchPlaybackStore(api: api)
        let coordinator = WatchPlaybackCoordinator(
            standalone: playback, library: api
        )
        let lyrics = WatchLyricsStore(api: api)

        self.api = api
        _connectivity = StateObject(wrappedValue: connectivity)
        _playback = StateObject(wrappedValue: playback)
        _coordinator = StateObject(wrappedValue: coordinator)
        _lyrics = StateObject(wrappedValue: lyrics)
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView(api: api)
                .environmentObject(connectivity)
                .environmentObject(playback)
                .environmentObject(coordinator)
                .environmentObject(lyrics)
                .environment(\.locale, appLanguage.locale)
                .tint(.accentColor)
                .onChange(of: appLanguage) { _, language in
                    L10n.activate(language)
                }
                .task {
                    connectivity.activate()
                }
        }
    }
}
