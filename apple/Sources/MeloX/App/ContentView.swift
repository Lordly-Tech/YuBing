import SwiftUI
import UIKit

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(PlayerStore.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var library
    @Environment(FloatingLyricsController.self) private var floatingLyrics
    @Environment(LyricsStore.self) private var lyrics

    @State private var selectedTab: AppTab
    @State private var searchFocusRequest = 0
    @State private var navigationPaths = [AppTab: NavigationPath]()
    @State private var playerPresentation: PlayerPresentation?
    @State private var pendingMusicRoute: MusicRoute?
    @State private var isSearchKeyboardAccessorySuppressed = false
    @State private var collectionDetailsByTab = [AppTab: Set<UUID>]()
    @Namespace private var playerTransitionNamespace
    @Namespace private var musicNavigationNamespace

    private let playerTransitionID = "now-playing"

    init(initialTab: AppTab = .home) {
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        playerAwareTabView
            .environment(\.musicUsesSidebar, usesTabletNavigation)
            .environment(\.musicNavigationNamespace, musicNavigationNamespace)
            .environment(\.openMusicRoute, OpenMusicRouteAction(action: openMusicRoute))
            .environment(\.setTabViewBottomAccessorySuppressed, SetTabViewBottomAccessorySuppressedAction {
                isSearchKeyboardAccessorySuppressed = $0
            })
            .fullScreenCover(item: $playerPresentation, onDismiss: finishPendingSongNavigation) { destination in
                switch destination {
                case .nowPlaying(let initialPage):
                    NowPlayingView(initialPage: initialPage)
                        .environment(\.openMusicRoute, OpenMusicRouteAction(action: openMusicRoute))
                        .presentationBackground(.clear)
                        .presentationContentInteraction(.resizes)
                        .navigationTransition(.zoom(sourceID: playerTransitionID, in: playerTransitionNamespace))
                }
            }
            .task(id: player.currentSong?.id) {
                let song = player.currentSong
                await lyrics.load(for: song)
                guard !Task.isCancelled, player.currentSong?.id == song?.id, lyrics.songID == song?.id else { return }
                player.setNowPlayingLyrics(lyrics.lyrics, for: song?.id)
            }
            .task { await floatingLyrics.monitor() }
            .background(alignment: .topLeading) {
                if floatingLyrics.isSupported {
                    FloatingLyricsPictureInPictureSource(controller: floatingLyrics)
                        .frame(width: FloatingLyricsPictureInPictureSource.sourceSize.width,
                               height: FloatingLyricsPictureInPictureSource.sourceSize.height)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: floatingLyrics.restorationRequestID) {
                guard player.currentSong != nil else {
                    floatingLyrics.completeRestoration(success: false)
                    return
                }
                presentPlayer(page: .lyrics)
                Task { @MainActor in
                    await Task.yield()
                    floatingLyrics.completeRestoration(success: true)
                }
            }
            .onAppear {
                guard usesTabletNavigation, settings.restoresLastSelectedTab,
                      navigationTabs.contains(settings.lastSelectedTab) else { return }
                selectedTab = settings.lastSelectedTab
            }
            .onChange(of: selectedTab) { _, tab in settings.lastSelectedTab = tab }
            .onChange(of: navigationTabs) { _, tabs in
                guard !tabs.contains(selectedTab) else { return }
                selectedTab = settings.fallbackNavigationTab
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { player.flushPlaybackSnapshot() }
            }
            .alert("ui.error.playback.title", isPresented: Binding(
                get: { player.playbackIssue != nil },
                set: { if !$0 { player.dismissPlaybackIssue() } }
            )) {
                if player.canPlayNext {
                    Button("ui.player.play_next") {
                        player.dismissPlaybackIssue()
                        Task { await player.next() }
                    }
                }
                Button("ui.common.ok", role: .cancel) { player.dismissPlaybackIssue() }
            } message: {
                Text(player.playbackIssue?.message ?? L10n.string("ui.error.playback.current_unavailable"))
            }
    }

    @ViewBuilder
    private var playerAwareTabView: some View {
        if #available(iOS 26.1, *) {
            tabs.tabViewBottomAccessory(
                isEnabled: player.currentSong != nil && !shouldHideMiniPlayer
            ) {
                miniPlayer
            }
        } else if #available(iOS 26, *) {
            tabs.tabViewBottomAccessory {
                if player.currentSong != nil && !shouldHideMiniPlayer {
                    miniPlayer
                }
            }
        } else {
            tabs
        }
    }

    @ViewBuilder
    private var miniPlayer: some View {
        if usesTabletNavigation {
            TabletMiniPlayerView(
                artworkTransitionID: playerTransitionID,
                artworkTransitionNamespace: playerTransitionNamespace,
                onExpand: presentPlayer
            )
        } else {
            MiniPlayerView(
                artworkTransitionID: playerTransitionID,
                artworkTransitionNamespace: playerTransitionNamespace
            ) {
                presentPlayer()
            }
        }
    }

    private var usesTabletNavigation: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
            && horizontalSizeClass == .regular
    }

    private var shouldHideMiniPlayer: Bool {
        selectedTab == .settings
            || (selectedTab == .search && isSearchKeyboardAccessorySuppressed)
            || !(collectionDetailsByTab[selectedTab]?.isEmpty ?? true)
    }

    private var sidebarHomeTabs: [AppTab] {
        let otherTabs = Set(settings.visibleTabs + sidebarLibraryTabs)
        return settings.homeTabs.filter { !otherTabs.contains($0) }
    }

    private var sidebarLibraryTabs: [AppTab] {
        let primaryTabs = Set(settings.visibleTabs)
        return settings.embeddedLibraryPages.map { AppTab(libraryPage: $0) }.filter { !primaryTabs.contains($0) }
    }

    private var navigationTabs: [AppTab] {
        settings.visibleTabs
            + (usesTabletNavigation ? sidebarHomeTabs + sidebarLibraryTabs : [])
    }

    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 26, *) {
            // Let iPad start with its compact tab bar. An expanded sidebar
            // overlays the focused cover in portrait. It remains user-selectable.
            baseTabs
                .tabBarMinimizeBehavior(usesTabletNavigation ? .never : .onScrollDown)
        } else {
            baseTabs
        }
    }

    private var baseTabs: some View {
        TabView(selection: Binding(
            get: { selectedTab },
            set: { tab in
                if tab == .search, selectedTab == .search {
                    navigationPaths[.search] = NavigationPath()
                    searchFocusRequest += 1
                }
                selectedTab = tab
            }
        )) {
            // The system search role can move Search out of the configured order.
            ForEach(settings.visibleTabs) { tab in
                Tab(tab.title, systemImage: tab.systemImage, value: tab) {
                    tabNavigationStack(for: tab)
                }
            }

            if usesTabletNavigation {
                if !sidebarHomeTabs.isEmpty {
                    TabSection("ui.navigation.home") {
                        ForEach(sidebarHomeTabs) { tab in
                            Tab(tab.title, systemImage: tab.systemImage, value: tab) {
                                tabNavigationStack(for: tab)
                            }
                        }
                    }
                    .tabPlacement(.sidebarOnly)
                }

                if !sidebarLibraryTabs.isEmpty {
                    TabSection("ui.navigation.library") {
                        ForEach(sidebarLibraryTabs) { tab in
                            Tab(
                                tab.libraryPage?.title ?? tab.title,
                                systemImage: tab.systemImage,
                                value: tab
                            ) {
                                tabNavigationStack(for: tab)
                            }
                        }
                    }
                    .tabPlacement(.sidebarOnly)
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }

    private func tabNavigationStack(for tab: AppTab) -> some View {
        NavigationStack(path: navigationPathBinding(for: tab)) {
            tabRoot(for: tab)
                .musicDestinations(in: musicNavigationNamespace)
        }
        .environment(\.setMusicCollectionDetailPresented, SetMusicCollectionDetailPresentedAction { id, isPresented in
            var detailIDs = collectionDetailsByTab[tab, default: []]
            if isPresented {
                detailIDs.insert(id)
            } else {
                detailIDs.remove(id)
            }
            collectionDetailsByTab[tab] = detailIDs.isEmpty ? nil : detailIDs
        })
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if #unavailable(iOS 26), player.currentSong != nil, !shouldHideMiniPlayer {
                miniPlayer
                    .background(.regularMaterial, in: .capsule)
                    .overlay { Capsule().strokeBorder(.primary.opacity(0.08)) }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .shadow(color: .black.opacity(0.10), radius: 8, y: 3)
            }
        }
    }

    private func presentPlayer(page: NowPlayingPage? = nil) {
        if let page, settings.rememberNowPlayingPage {
            settings.rememberedNowPlayingPage = page.rawValue
        }
        playerPresentation = .nowPlaying(initialPage: page ?? initialNowPlayingPage)
    }

    @ViewBuilder
    private func tabRoot(for tab: AppTab) -> some View {
        switch tab {
        case .home: HomeView()
        case .library: LibraryView()
        case .search: SearchView(focusRequest: searchFocusRequest)
        case .settings: SettingsView()
        default:
            if let page = tab.libraryPage { LibraryView(fixedPage: page) }
        }
    }

    private func navigationPathBinding(
        for tab: AppTab
    ) -> Binding<NavigationPath> {
        Binding(
            get: {
                navigationPaths[tab] ?? NavigationPath()
            },
            set: {
                navigationPaths[tab] = $0
            }
        )
    }

    private var initialNowPlayingPage: NowPlayingPage {
        guard settings.rememberNowPlayingPage else { return .artwork }
        return NowPlayingPage(rawValue: settings.rememberedNowPlayingPage) ?? .artwork
    }

    private func openMusicRoute(_ route: MusicRoute) {
        guard playerPresentation == nil else {
            pendingMusicRoute = route
            playerPresentation = nil
            return
        }
        navigate(to: route)
    }

    private func finishPendingSongNavigation() {
        guard let route = pendingMusicRoute else { return }
        pendingMusicRoute = nil
        navigate(to: route)
    }

    private func navigate(to route: MusicRoute) {
        var path = navigationPaths[selectedTab] ?? NavigationPath()
        path.append(route)
        navigationPaths[selectedTab] = path
    }
}
