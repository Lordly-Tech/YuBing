import SwiftUI

struct WatchSettingsView: View {
    @EnvironmentObject private var coordinator: WatchPlaybackCoordinator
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
                if coordinator.library.onWatch || coordinator.effectiveStreamingQuality != nil {
                    NavigationLink {
                        WatchAudioSettingsView()
                    } label: {
                        Label("ui.watch.settings.audio", systemImage: "speaker.wave.2")
                    }
                    .accessibilityIdentifier("watch-settings-audio")
                }

                NavigationLink {
                    WatchPlaybackBehaviorSettingsView()
                } label: {
                    Label("ui.watch.settings.playback_behavior", systemImage: "repeat")
                }
                .accessibilityIdentifier("watch-settings-behavior")

                NavigationLink {
                    WatchPlayerAppearanceSettingsView()
                } label: {
                    Label("ui.watch.settings.player_appearance", systemImage: "rectangle.inset.filled")
                }
                .accessibilityIdentifier("watch-settings-appearance")
            }

            Section("ui.common.lyrics") {
                NavigationLink {
                    WatchLyricsSettingsView()
                } label: {
                    Label("ui.watch.settings.lyrics", systemImage: "quote.bubble")
                }
                .accessibilityIdentifier("watch-settings-lyrics")
            }
        }
        .navigationTitle("ui.watch.settings.title")
    }
}
