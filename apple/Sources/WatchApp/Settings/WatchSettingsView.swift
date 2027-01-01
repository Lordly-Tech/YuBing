import SwiftUI

struct WatchSettingsView: View {
    @AppStorage(AppLanguage.storageKey)
    private var appLanguage: AppLanguage = .system

    var body: some View {
        List {
            Section("ui.settings.language.section") {
                Picker(
                    "ui.settings.language.picker",
                    selection: Binding(
                        get: { appLanguage },
                        set: { language in
                            L10n.activate(language)
                            appLanguage = language
                        }
                    )
                ) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title)
                            .tag(language)
                    }
                }
            }

            Section("ui.watch.settings.player") {
                NavigationLink {
                    WatchPlaybackBehaviorSettingsView()
                } label: {
                    Label("ui.settings.playback.section.behavior", systemImage: "repeat")
                }
                .accessibilityIdentifier("watch-settings-behavior")

                NavigationLink {
                    WatchPlayerAppearanceSettingsView()
                } label: {
                    Label("ui.settings.catalog.player_appearance.title", systemImage: "rectangle.inset.filled")
                }
                .accessibilityIdentifier("watch-settings-appearance")
            }

            Section("ui.common.lyrics") {
                NavigationLink {
                    WatchLyricsSettingsView()
                } label: {
                    Label("ui.settings.lyrics.title", systemImage: "quote.bubble")
                }
                .accessibilityIdentifier("watch-settings-lyrics")
            }
        }
        .navigationTitle("ui.settings.title")
    }
}
