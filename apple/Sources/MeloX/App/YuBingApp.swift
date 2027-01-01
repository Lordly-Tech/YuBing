import SwiftUI

@main
@MainActor
struct YuBingApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var settings: AppSettings
    @State private var library: LibraryStore
    @State private var player: PlayerStore
    @State private var lyrics: LyricsStore
    @State private var floatingLyrics: FloatingLyricsController
    @State private var watchSync: PhoneWatchSyncService
    @State private var screenAwake = ScreenAwakeCoordinator()
    @State private var showingHistory = false
    @State private var started = false
    private let persistence: PlaybackPersistence
    private let migration: LegacyLibraryMigration

    init() {
        ProStore.shared.start()
        var localMusic = LocalMusicLibrary.shared
        var defaults = UserDefaults.standard
        var support = URL.applicationSupportDirectory.appending(path: "YuBing Music")
        #if DEBUG
        if let fixture = SimulatorMusicFixture.prepare() {
            localMusic = fixture.localMusic
            defaults = fixture.defaults
            support = fixture.support
        }
        #endif

        let settings = AppSettings(defaults: defaults)
        let library = LibraryStore(localMusic: localMusic, defaults: defaults)
        let persistence = PlaybackPersistence(defaults: defaults)
        migration = LegacyLibraryMigration(support: support, defaults: defaults)
        self.persistence = persistence
        _settings = State(initialValue: settings)
        _library = State(initialValue: library)
        let player = PlayerStore(settings: settings, library: library, localMusic: localMusic, persistence: persistence)
        let lyrics = LyricsStore(localMusic: localMusic)
        _player = State(initialValue: player)
        _lyrics = State(initialValue: lyrics)
        _floatingLyrics = State(initialValue: FloatingLyricsController(player: player, settings: settings, lyricsStore: lyrics))
        _watchSync = State(initialValue: PhoneWatchSyncService(library: library, player: player))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(initialTab: settings.launchTab)
                .sheet(isPresented: $showingHistory) { TransferHistorySheet() }
                .tint(Color("AccentColor"))
                .environment(settings)
                .environment(library)
                .environment(player)
                .environment(watchSync)
                .environment(lyrics)
                .environment(screenAwake)
                .environment(floatingLyrics)
                .environment(\.locale, settings.appLanguage.locale)
                .preferredColorScheme(settings.appearance.preferredColorScheme)
                .task { await start() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background { library.transfers.save() }
                    guard phase == .active, started else { return }
                    Task { await ProStore.shared.refresh() }
                    Task { await updateLibrary() }
                }
                .onChange(of: library.network.catalogRevision) {
                    if started { Task { await player.reconcileLibrary() } }
                }
                .onOpenURL(perform: importExternalFile)
        }
    }

    private func start() async {
        guard !started else { return }
        await updateLibrary(migrating: true)
        guard !Task.isCancelled else { return }
        await library.network.restore()
        await player.restore()
        started = !Task.isCancelled
        watchSync.start()
    }

    private func updateLibrary(migrating: Bool = false) async {
        let localMusic = library.localMusic
        var scanCompleted = false
        do {
            try FileManager.default.createDirectory(at: localMusic.legacyRoot, withIntermediateDirectories: true)
            try await localMusic.scan(localMusic.legacyRoot, automatically: true)
            scanCompleted = true
        } catch is ImportLimitReached {
            // Avoid repeating the same alert every time the app enters the foreground.
        } catch { library.reportError(error) }
        if migrating && !Task.isCancelled {
            do {
                try await migration.run(library: library, playback: persistence, scanCompleted: scanCompleted)
            } catch { library.reportError(error) }
        }
        await library.refresh()
        if !migrating { await player.reconcileLibrary() }
    }

    private func importExternalFile(_ url: URL) {
        guard url.isFileURL else { return }
        guard let job = library.transfers.enqueue(.file, [url.lastPathComponent]).first else { return }
        showingHistory = true
        library.transfers.update(job, .preparing)
        let hasAccess = url.startAccessingSecurityScopedResource()
        Task {
            defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
            do {
                let id = try await library.localMusic.importFile(url)
                library.transfers.update(job, .completed)
                await library.refresh()
                let resolvedID = library.canonicalID(id)
                if let song = library.localSongs.first(where: { $0.id == resolvedID }) {
                    await player.play(song, in: library.localSongs)
                }
            } catch { library.transfers.update(job, .failed, detail: error.localizedDescription) }
        }
    }
}
