import Foundation

enum SettingsRoute: Hashable {
    case pro
    case playback
    case playerAppearance
    case lyrics
    case floatingLyrics
    case systemPlayback
    case general
    case tabLayout
    case storage
    case about
}

struct SettingsCatalogSection: Identifiable {
    let title: String
    let items: [SettingsCatalogItem]

    var id: String { title }
}

struct SettingsCatalogItem {
    let route: SettingsRoute
    let title: String
    let subtitle: String
    let systemImage: String
    let keywords: [String]

    func matches(_ query: String) -> Bool {
        SettingsCatalog.matches(
            query,
            values: [title, subtitle] + keywords
        )
    }
}

enum SettingsCatalog {
    static var sections: [SettingsCatalogSection] {
        [
            .init(title: L10n.string("ui.settings.catalog.content_storage.section"), items: [
                .init(route: .storage, title: L10n.string("ui.transfer.root"),
                      subtitle: L10n.string("ui.transfer.root.subtitle"), systemImage: "arrow.left.arrow.right",
                      keywords: L10n.keywords("ui.settings.catalog.storage.keywords")),
                .init(route: .pro, title: L10n.string("ui.pro.name"),
                      subtitle: L10n.string("ui.pro.unlimited"), systemImage: "record.circle",
                      keywords: L10n.keywords("ui.pro.keywords")),
            ]),
            .init(title: L10n.string("ui.settings.catalog.player.section"), items: [
                item(.playback, "playback", "play.circle"),
                item(.playerAppearance, "player_appearance", "paintpalette"),
                item(.lyrics, "lyrics", "quote.bubble"),
                item(.floatingLyrics, "floating", "pip"),
                item(.systemPlayback, "system_lyrics", "waveform"),
            ]),
            .init(title: L10n.string("ui.settings.catalog.interface.section"), items: [
                item(.tabLayout, "tab_layout", "rectangle.bottomthird.inset.filled"),
                item(.general, "general", "gearshape"),
            ]),
            .init(title: L10n.string("ui.settings.catalog.about.section"), items: [
                item(.about, "about", "info.circle"),
            ]),
        ]
    }

    private static func item(_ route: SettingsRoute, _ key: String, _ icon: String) -> SettingsCatalogItem {
        let prefix = "ui.settings.catalog.\(key)"
        return .init(route: route, title: L10n.string("\(prefix).title"),
                     subtitle: L10n.string("\(prefix).subtitle"), systemImage: icon,
                     keywords: L10n.keywords("\(prefix).keywords"))
    }

    static func filteredSections(
        matching query: String
    ) -> [SettingsCatalogSection] {
        let normalizedQuery = normalized(query)
        guard !normalizedQuery.isEmpty else { return sections }

        return sections.compactMap { section in
            let items = section.items.filter {
                $0.matches(normalizedQuery)
            }
            guard !items.isEmpty else { return nil }
            return SettingsCatalogSection(
                title: section.title,
                items: items
            )
        }
    }

    static func matchesReset(_ query: String) -> Bool {
        matches(
            query,
            values: L10n.keywords("ui.settings.catalog.reset.keywords")
        )
    }

    static func matches(
        _ query: String,
        values: [String]
    ) -> Bool {
        let normalizedQuery = normalized(query)
        guard !normalizedQuery.isEmpty else { return true }

        let searchableText = values
            .joined(separator: " ")
            .lowercased()

        return normalizedQuery
            .split(whereSeparator: \.isWhitespace)
            .allSatisfy { searchableText.contains($0) }
    }

    private static func normalized(_ query: String) -> String {
        query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }
}
