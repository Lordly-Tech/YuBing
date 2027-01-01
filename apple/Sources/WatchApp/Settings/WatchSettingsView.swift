import SwiftUI

struct WatchSettingsView: View {
    @AppStorage(AppLanguage.storageKey)
    private var appLanguage: AppLanguage = .system
    @AppStorage(WatchPreferenceKey.lyricsAlwaysOn)
    private var lyricsAlwaysOn = false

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
                    WatchPlayerAppearanceSettingsView()
                } label: {
                    Label("ui.settings.catalog.player_appearance.title", systemImage: "rectangle.inset.filled")
                }
                .accessibilityIdentifier("watch-settings-appearance")

                Toggle("ui.watch.settings.lyrics_always_on", isOn: $lyricsAlwaysOn)
                    .accessibilityIdentifier("watch-settings-lyrics-always-on")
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
