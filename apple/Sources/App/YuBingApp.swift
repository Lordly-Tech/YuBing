import SwiftUI

@main
@MainActor
struct YuBingApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var library: LibraryStore
    @State private var player: PlaybackController
    @State private var started = false

    init() {
        #if DEBUG
        let library = LibraryStore(paths: SimulatorFixtures.pathsIfRequested() ?? LibraryPaths())
        #else
        let library = LibraryStore()
        #endif
        let player = PlaybackController(paths: library.paths, disk: library.disk)
        player.onPlay = { [weak library] track in library?.recordPlayback(track) }
        _library = State(initialValue: library)
        _player = State(initialValue: player)
    }

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .environment(library)
                .environment(player)
                .tint(YuBingPalette.accent)
                .task {
                    guard !started else { return }
                    await library.refresh()
                    if library.ready { player.restore(using: library.tracksByID) }
                    started = true
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background { player.persist() }
                    if phase == .active, started {
                        Task {
                            await library.refresh()
                            if library.ready { player.restore(using: library.tracksByID) }
                            player.reloadLyrics()
                        }
                    }
                }
                .onOpenURL { url in
                    guard url.isFileURL else { return }
                    let access = url.startAccessingSecurityScopedResource()
                    Task {
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        await library.importFiles([url])
                        player.reloadLyrics()
                    }
                }
        }
    }
}

enum YuBingPalette {
    static let accent = Color(red: 0.77, green: 0.20, blue: 0.30)
    static let playerAccent = Color(red: 1, green: 0.66, blue: 0.70)
}

struct AppRoot: View {
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackController.self) private var player
    @State private var showPlayer = false
    @State private var importPresented = false
    @State private var selectedTab: Tab = .library

    enum Tab { case library, search, settings }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                LibraryHome(importFiles: { importPresented = true })
            }
            .withMiniPlayer { showPlayer = true }
            .tabItem { Label("资料库", systemImage: "music.note.house.fill") }
            .tag(Tab.library)

            NavigationStack { MusicSearch() }
                .withMiniPlayer { showPlayer = true }
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
                .tag(Tab.search)

            NavigationStack { PlayerSettings() }
                .withMiniPlayer { showPlayer = true }
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .fileImporter(isPresented: $importPresented, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): Task { await library.importFiles(urls); player.reloadLyrics() }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError { library.failure = error.localizedDescription }
            }
        }
        .fullScreenCover(isPresented: $showPlayer) { NowPlayingScreen() }
        .alert("导入或曲库错误", isPresented: Binding(get: { library.failure != nil }, set: { if !$0 { library.failure = nil } })) {
            Button("好", role: .cancel) { library.failure = nil }
        } message: { Text(library.failure ?? "") }
        .alert("播放失败", isPresented: Binding(get: { player.failure != nil && !showPlayer }, set: { if !$0 { player.failure = nil } })) {
            Button("好", role: .cancel) { player.failure = nil }
        } message: { Text(player.failure ?? "") }
    }
}

private struct MiniPlayerInset: ViewModifier {
    @Environment(PlaybackController.self) private var player
    let open: () -> Void

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if let track = player.track { MiniPlayer(track: track, open: open) }
        }
    }
}

private extension View {
    func withMiniPlayer(_ open: @escaping () -> Void) -> some View { modifier(MiniPlayerInset(open: open)) }
}
