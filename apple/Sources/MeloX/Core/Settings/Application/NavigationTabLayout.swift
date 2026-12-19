import Foundation
import Observation

@MainActor
@Observable
final class NavigationTabLayout {
    private static let storageKey = "yubing.navigation.pageLayout"
    private static let primaryTabs: [AppTab] = [.home, .library, .search, .settings]
    private let defaults: UserDefaults
    private var sections: [AppPagePlacement: OrderedNavigationItems<AppTab>]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let stored = defaults.dictionary(forKey: Self.storageKey) as? [String: [String: [String]]] ?? [:]
        sections = Self.defaultSections(stored: stored)
    }

    subscript(_ placement: AppPagePlacement) -> OrderedNavigationItems<AppTab> {
        // All three sections are initialized together, including when empty.
        sections[placement]!
    }

    static func isAlwaysVisible(_ tab: AppTab, in placement: AppPagePlacement) -> Bool {
        placement == .tabBar && (tab == .search || tab == .settings)
    }

    func setTab(_ tab: AppTab, visible: Bool, in placement: AppPagePlacement) {
        guard sections[placement]?.order.contains(tab) == true,
              !Self.isAlwaysVisible(tab, in: placement) else { return }
        sections[placement]?.setVisible(tab, visible)
        save()
    }

    func reorder(_ tabs: [AppTab], in placement: AppPagePlacement) {
        sections[placement]?.reorder(tabs)
        save()
    }

    func reset() {
        sections = Self.defaultSections(stored: [:])
        save()
    }

    private static func defaultSections(stored: [String: [String: [String]]]) -> [AppPagePlacement: OrderedNavigationItems<AppTab>] {
        let pages = AppTab.libraryContentPages
        var tabBar = OrderedNavigationItems(
            candidates: primaryTabs + pages, initiallyVisible: primaryTabs, stored: stored["tabBar"]
        )
        // Earlier layouts appended Search outside the saved order. Keep custom library shortcuts.
        if let previous = stored["tabBar"], previous["order"]?.contains(AppTab.search.rawValue) != true {
            let shortcuts = tabBar.visibleItems.filter { $0.libraryPage != nil }
            let hidden = tabBar.order.filter { $0.libraryPage != nil && !tabBar.visible.contains($0) }
            tabBar.reorder([.home, .library, .search] + shortcuts + [.settings] + hidden)
        }
        for tab in primaryTabs where isAlwaysVisible(tab, in: .tabBar) {
            tabBar.setVisible(tab, true)
        }
        return [
            .home: .init(candidates: pages, initiallyVisible: pages, stored: stored["home"]),
            .library: .init(candidates: pages, initiallyVisible: pages, stored: stored["library"]),
            .tabBar: tabBar,
        ]
    }

    private func save() {
        defaults.set(Dictionary(uniqueKeysWithValues: sections.map { ($0.key.rawValue, $0.value.storedValue) }),
                     forKey: Self.storageKey)
    }

}
