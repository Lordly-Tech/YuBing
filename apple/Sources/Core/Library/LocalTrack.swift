import Foundation

struct LocalTrack: Codable, Hashable, Identifiable, Sendable {
    let id: String
    var title: String
    var artist: String = ""
    var album: String = ""
    var albumArtist: String = ""
    var trackNumber: Int? = nil
    var discNumber: Int? = nil
    var duration: TimeInterval = 0
    var artworkKey: String? = nil
    var embeddedLyrics: String? = nil

    var fileName: String { (id as NSString).lastPathComponent }
    var fileFormat: String { (id as NSString).pathExtension.uppercased() }
    var artistTitle: String { artist.isEmpty ? String(localized: "未知艺人") : artist }
    var albumTitle: String { album.isEmpty ? String(localized: "未知专辑") : album }
    var collectionArtist: String { albumArtist.isEmpty ? artist : albumArtist }

    func matches(_ query: String) -> Bool {
        query.split(whereSeparator: \.isWhitespace).allSatisfy { term in
            [title, artist, album, albumArtist, fileName].contains { $0.localizedStandardContains(term) }
        }
    }

    static func inTitleOrder(_ lhs: Self, _ rhs: Self) -> Bool {
        let result = lhs.title.localizedStandardCompare(rhs.title)
        return result == .orderedSame ? lhs.id < rhs.id : result == .orderedAscending
    }

    static func inAlbumOrder(_ lhs: Self, _ rhs: Self) -> Bool {
        if (lhs.discNumber ?? 1) != (rhs.discNumber ?? 1) { return (lhs.discNumber ?? 1) < (rhs.discNumber ?? 1) }
        if (lhs.trackNumber ?? Int.max) != (rhs.trackNumber ?? Int.max) {
            return (lhs.trackNumber ?? Int.max) < (rhs.trackNumber ?? Int.max)
        }
        return inTitleOrder(lhs, rhs)
    }
}

struct TrackGroup: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let tracks: [LocalTrack]

    static func albums(from tracks: [LocalTrack]) -> [Self] {
        Dictionary(grouping: tracks) { track in
            [normalized(track.album), normalized(track.collectionArtist)]
        }.map { key, values in
            let ordered = values.sorted(by: LocalTrack.inAlbumOrder)
            let first = ordered[0]
            return Self(id: key.joined(separator: "\u{001F}"), title: first.albumTitle,
                        subtitle: first.collectionArtist.isEmpty ? first.artistTitle : first.collectionArtist,
                        tracks: ordered)
        }.sorted(by: ordered)
    }

    static func artists(from tracks: [LocalTrack]) -> [Self] {
        Dictionary(grouping: tracks, by: { normalized($0.artist) }).map { key, values in
            let ordered = values.sorted(by: LocalTrack.inTitleOrder)
            return Self(id: key, title: ordered[0].artistTitle, subtitle: "", tracks: ordered)
        }.sorted(by: ordered)
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func ordered(_ a: Self, _ b: Self) -> Bool {
        let title = a.title.localizedStandardCompare(b.title)
        if title != .orderedSame { return title == .orderedAscending }
        return a.id < b.id
    }
}

struct LocalPlaylist: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var trackPaths: [String] = []
}

struct LibraryPreferences: Codable, Sendable {
    var favorites: Set<String> = []
    var recent: [String] = []
    var playlists: [LocalPlaylist] = []

    static func migrate(from defaults: UserDefaults = .standard) -> Self {
        var result = Self()
        result.favorites = Set(defaults.stringArray(forKey: "folio.favoritePaths") ?? [])
        result.recent = Array((defaults.stringArray(forKey: "folio.recentPaths") ?? []).prefix(60))
        if let data = defaults.data(forKey: "yubing.musicPlaylists"),
           let previous = try? JSONDecoder().decode([LocalPlaylist].self, from: data) {
            let liked = defaults.string(forKey: "yubing.likedMusicPlaylistID").flatMap(UUID.init(uuidString:))
                ?? previous.first(where: { $0.name == "我喜欢" })?.id
            for playlist in previous {
                if playlist.id == liked { result.favorites.formUnion(playlist.trackPaths) }
                else { result.playlists.append(playlist) }
            }
        }
        return result
    }
}

extension TimeInterval {
    var playerTime: String {
        let seconds = Int(isFinite ? min(max(self, 0), 3_599_999) : 0)
        if seconds >= 3600 { return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
