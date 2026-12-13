import SwiftUI

struct HomeQuickAction: Identifiable {
    let page: LibraryPage
    var id: String { page.id }
    var title: String { page.title }
    var systemImage: String { page.systemImage }
    var eyebrow: String { L10n.string("ui.navigation.library") }
    var subtitle: String { L10n.string("ui.offline.home.\(page.id).detail") }

    var colors: [Color] {
        switch page {
        case .localMusic: [.pink, .red]
        case .albums: [.purple, .indigo]
        case .songs: [.pink, .purple]
        case .history: [.indigo, .purple]
        case .artists: [.cyan, .blue]
        case .playlists: [.mint, .teal]
        }
    }
}

struct HomeQuickActionsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.musicShelfLayout) private var layout
    @ScaledMetric(relativeTo: .body) private var compactCardWidth = 230.0

    let perform: (HomeQuickAction) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 16) {
                ForEach(settings.homeTabs.compactMap(\.libraryPage).map(HomeQuickAction.init)) { action in
                    Button {
                        perform(action)
                    } label: {
                        HomeEditorialCard(
                            eyebrow: action.eyebrow,
                            title: action.title,
                            subtitle: action.subtitle,
                            systemImage: action.systemImage,
                            colors: action.colors,
                            isCompact: settings.compactHomeQuickActions
                        )
                    }
                    .containerRelativeFrame(.horizontal) {
                        length, _ in
                        settings.compactHomeQuickActions
                            ? min(length, compactCardWidth)
                            : min(length * 0.86, 340)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L10n.format("ui.home.action.open_hint", action.title))
                    .accessibilityIdentifier("home-action-\(action.id)")
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, layout.horizontalPadding, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
    }

}
