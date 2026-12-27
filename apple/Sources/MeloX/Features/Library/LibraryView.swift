import SwiftUI

struct LibraryView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(LibraryStore.self) private var library
    @Environment(AppSettings.self) private var settings

    @Environment(LyricsStore.self) private var lyrics
    @Environment(PlayerStore.self) private var player

    private let fixedPage: LibraryPage?
    private let showsNavigationTitle: Bool

    @State private var section: LibraryPage
    @State private var hasAppliedInitialPage = false
    @State private var searchQuery = ""

    init(
        fixedPage: LibraryPage? = nil,
        showsNavigationTitle: Bool = true
    ) {
        self.fixedPage = fixedPage
        self.showsNavigationTitle = showsNavigationTitle
        _section = State(initialValue: fixedPage ?? .localMusic)
    }

    private var availablePages: [LibraryPage] {
        fixedPage.map { [$0] } ?? settings.embeddedLibraryPages
    }

    var body: some View {
        VStack(spacing: 0) {
            if fixedPage == nil, !availablePages.isEmpty {
                pagePicker.pickerStyle(.segmented)
                    .accessibilityIdentifier("library-category-picker")
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(.background)
            }

            if availablePages.isEmpty {
                ContentUnavailableView(
                    "ui.library.no_visible_pages",
                    systemImage: "rectangle.3.group",
                    description: Text("ui.settings.tab_layout.empty_pages_hint")
                )
            } else {
                libraryContent.id(library.network.selectedID)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .libraryNavigationTitle(
            fixedPage.map { categoryTitle($0) } ?? library.network.selected?.name ?? L10n.string("ui.navigation.library"),
            isPresented: showsNavigationTitle,
            usesInlineTitle: false
        )
        .librarySearchable(
            text: $searchQuery,
            prompt: searchPrompt,
            isEnabled: canSearchCurrentPage
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("ui.library.category_picker", systemImage: "line.3.horizontal.decrease.circle") {
                    Picker("ui.service.source", selection: Binding(
                        get: { library.network.selectedID }, set: { library.network.select($0) }
                    )) {
                        Label("ui.local_music.title", systemImage: "internaldrive").tag(nil as UUID?)
                        ForEach(library.network.services) { service in
                            Label(service.name, systemImage: service.kind.icon).tag(Optional(service.id))
                        }
                    }.pickerStyle(.inline)
                    if fixedPage == nil, !availablePages.isEmpty {
                        Divider()
                        Picker("ui.library.category_picker", selection: $section) {
                            ForEach(availablePages) { page in
                                Label(categoryTitle(page), systemImage: page == .localMusic ? "music.note" : page.systemImage).tag(page)
                            }
                        }.pickerStyle(.inline)
                    }
                }
                .accessibilityIdentifier("library-source-filter")
            }
        }
        .onAppear {
            guard !hasAppliedInitialPage else { return }
            hasAppliedInitialPage = true
            if let fixedPage {
                section = fixedPage
            } else {
                section = availablePages.contains(settings.initialLibraryPage)
                    ? settings.initialLibraryPage
                    : availablePages.first ?? .localMusic
            }
        }
        .onChange(of: library.network.selectedID) { searchQuery = "" }
        .onChange(of: section) { _, page in
            if fixedPage == nil {
                settings.lastLibraryPage = page
            }
        }
        .onChange(of: settings.lastLibraryPage) { _, page in
            guard fixedPage == nil,
                  settings.restoresLastLibraryPage,
                  availablePages.contains(page),
                  section != page else { return }
            section = page
        }
        .onChange(of: availablePages) { _, pages in
            guard fixedPage == nil,
                  let firstPage = pages.first,
                  !pages.contains(section) else {
                return
            }
            section = firstPage
        }
        .alert(
            "ui.library.error.title",
            isPresented: Binding(
                get: { library.errorMessage != nil },
                set: { presented in
                    if !presented {
                        library.clearError()
                    }
                }
            )
        ) {
            Button("ui.common.ok", role: .cancel) {
                library.clearError()
            }
        } message: {
            Text(library.errorMessage ?? L10n.string("ui.common.unknown_error"))
        }
    }

    private func categoryTitle(_ page: LibraryPage) -> String {
        page == .localMusic ? L10n.string("ui.library.songs") : page.title
    }

    private var pagePicker: some View {
        Picker("ui.library.category_picker", selection: $section) {
            ForEach(primaryPages) { item in
                Text(categoryTitle(item)).tag(item)
            }
        }
    }

    private var primaryPages: [LibraryPage] {
        guard horizontalSizeClass == .compact, availablePages.count > 4 else { return availablePages }
        let preferred: [LibraryPage] = [.localMusic, .playlists, .history]
        var pages = preferred.filter(availablePages.contains)
        if !pages.contains(section), availablePages.contains(section) { pages.append(section) }
        return pages.isEmpty ? Array(availablePages.prefix(3)) : pages
    }

    @ViewBuilder
    private var libraryContent: some View {
        switch section {
        case .localMusic:
            if library.network.selectedID != nil {
                LibrarySongsView(searchQuery: searchQuery, favoritesOnly: false)
            } else {
                LocalMusicView(player: player, lyrics: lyrics, query: searchQuery)
            }
        case .songs: LibrarySongsView(searchQuery: searchQuery)
        case .playlists: LibraryPlaylistsView(searchQuery: searchQuery)
        case .artists: LibraryArtistsView(searchQuery: searchQuery)
        case .albums: LibraryAlbumsView(searchQuery: searchQuery)
        case .history: LibraryHistoryView(searchQuery: searchQuery)
        }
    }

    private var canSearchCurrentPage: Bool { !availablePages.isEmpty }

    private var searchPrompt: String {
        switch section {
        case .localMusic: L10n.string("ui.library.search.songs")
        case .songs: L10n.string("ui.library.search.favorite_songs")
        case .playlists: L10n.string("ui.library.search.favorite_playlists")
        case .artists: L10n.string("ui.library.artists.search")
        case .albums: L10n.string("ui.offline.search.albums")
        case .history: L10n.string("ui.library.search.history")
        }
    }
}

private extension View {
    @ViewBuilder
    func libraryNavigationTitle(
        _ title: String,
        isPresented: Bool,
        usesInlineTitle: Bool
    ) -> some View {
        if isPresented {
            navigationTitle(title)
                .navigationBarTitleDisplayMode(usesInlineTitle ? .inline : .automatic)
        } else {
            self
        }
    }

    @ViewBuilder
    func librarySearchable(
        text: Binding<String>,
        prompt: String,
        isEnabled: Bool
    ) -> some View {
        if isEnabled {
            searchable(
                text: text,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text(prompt)
            )
        } else {
            self
        }
    }
}
