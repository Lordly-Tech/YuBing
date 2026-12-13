import Foundation
import Observation

@MainActor
@Observable
final class NavigationTabLayout {
    private static let storageKey = "yubing.navigation.pageLayout"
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

    func setTab(_ tab: AppTab, visible: Bool, in placement: AppPagePlacement) {
        guard sections[placement]?.order.contains(tab) == true else { return }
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
        return [
            .home: .init(candidates: pages, initiallyVisible: pages, stored: stored["home"]),
            .library: .init(candidates: pages, initiallyVisible: pages, stored: stored["library"]),
            .tabBar: .init(candidates: [.home, .library, .settings] + pages, initiallyVisible: [.home, .library, .settings], stored: stored["tabBar"]),
        ]
    }

    private func save() {
        defaults.set(Dictionary(uniqueKeysWithValues: sections.map { ($0.key.rawValue, $0.value.storedValue) }),
                     forKey: Self.storageKey)
    }

}
