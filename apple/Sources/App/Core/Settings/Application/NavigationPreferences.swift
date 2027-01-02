import Foundation

enum AppTab: String, CaseIterable, Identifiable {
    case home, library, settings, librarySongs, libraryPlaylists, libraryArtists
    case libraryAlbums, libraryLocalMusic, libraryHistory, search

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: L10n.string("ui.navigation.home")
        case .library: L10n.string("ui.navigation.library")
        case .settings: L10n.string("ui.settings.title")
        case .search: L10n.string("ui.navigation.search")
        default: libraryPage?.title ?? ""
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .library: "music.note.list"
        case .settings: "gearshape"
        case .search: "magnifyingglass"
        default: libraryPage?.systemImage ?? "music.note"
        }
    }

    var libraryPage: LibraryPage? {
        switch self {
        case .librarySongs: .songs
        case .libraryPlaylists: .playlists
        case .libraryArtists: .artists
        case .libraryAlbums: .albums
        case .libraryLocalMusic: .localMusic
        case .libraryHistory: .history
        case .home, .library, .settings, .search: nil
        }
    }

    var settingsTitle: String { title }

    static var libraryContentPages: [AppTab] { LibraryPage.allCases.map(AppTab.init(libraryPage:)) }

    init(libraryPage: LibraryPage) {
        switch libraryPage {
        case .songs: self = .librarySongs
        case .playlists: self = .libraryPlaylists
        case .artists: self = .libraryArtists
        case .albums: self = .libraryAlbums
        case .localMusic: self = .libraryLocalMusic
        case .history: self = .libraryHistory
        }
    }
}

enum AppPagePlacement: String, CaseIterable, Identifiable {
    case home, tabBar, library
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: L10n.string("ui.navigation.home")
        case .tabBar: L10n.string("ui.settings.navigation.placement.tab_bar")
        case .library: L10n.string("ui.navigation.library")
        }
    }
}

enum LibraryPage: String, CaseIterable, Identifiable {
    case localMusic, songs, playlists, albums, artists, history
    var id: String { rawValue }
    var title: String {
        switch self {
        case .localMusic: L10n.string("ui.local_music.title")
        case .songs: L10n.string("ui.navigation.library.liked_songs")
        case .playlists: L10n.string("ui.common.playlists")
        case .albums: L10n.string("ui.common.albums")
        case .artists: L10n.string("ui.library.artists.title")
        case .history: L10n.string("ui.navigation.recently_played")
        }
    }

    var systemImage: String {
        switch self {
        case .localMusic: "folder"
        case .songs: "heart"
        case .playlists: "music.note.list"
        case .albums: "square.stack"
        case .artists: "music.mic"
        case .history: "clock"
        }
    }
}
