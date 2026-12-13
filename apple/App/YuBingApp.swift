import SwiftUI

@main
struct YuBingApp: App {
    @AppStorage(AppLocalization.preferenceKey) private var appLanguageRaw = AppLanguage.system.rawValue
    @StateObject private var store = LibraryStore()
    @StateObject private var player = AudioPlayerController()
    @State private var appSettings: AppSettings
    @State private var screenAwakeCoordinator: ScreenAwakeCoordinator
    @StateObject private var readingStore = ReadingStore()
    @StateObject private var wifiTransfer = WiFiTransferService()
    #if os(iOS)
    @StateObject private var watchTransfer = WatchTransferService()
    #endif

    init() {
        _appSettings = State(initialValue: AppSettings())
        _screenAwakeCoordinator = State(initialValue: ScreenAwakeCoordinator())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(appSettings.appearance.colorScheme)
                .environment(\.locale, Locale(identifier: appLanguage.localeIdentifier))
                .id(appLanguage.localeIdentifier)
                .environmentObject(store)
                .environmentObject(player)
                .environment(appSettings)
                .environment(screenAwakeCoordinator)
                .environmentObject(readingStore)
                .environmentObject(wifiTransfer)
                .onAppear { wifiTransfer.attach(store: store) }
                #if os(iOS)
                .environmentObject(watchTransfer)
                .onAppear { watchTransfer.attach(readingStore: readingStore) }
                #endif
                .onOpenURL { url in
                    if url.scheme == "yubing" {
                        let section = url.host.flatMap(AppSection.init(rawValue:)) ?? .music
                        NotificationCenter.default.post(name: .yuBingOpenSection, object: section)
                    } else if url.isFileURL {
                        player.refreshImportedLyrics(for: store.importMusicFiles([url]))
                        NotificationCenter.default.post(name: .yuBingOpenSection, object: AppSection.music)
                    }
                }
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 760)
        .windowToolbarStyle(.unified)
        #endif
    }

    private var appLanguage: AppLanguage {
        AppLanguage(rawValue: appLanguageRaw) ?? .system
    }
}

@MainActor
extension AudioPlayerController {
    func refreshImportedLyrics(for tracks: [LibraryItem]) {
        guard !tracks.isEmpty else { return }
        Task { [weak self] in
            for track in tracks {
                let metadata = await EmbeddedAudioMetadata.load(from: track.url)
                self?.registerMetadata(metadata, for: track)
            }
        }
    }
}
