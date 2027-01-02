import SwiftUI

struct PlaybackSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PlayerStore.self) private var player

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                Picker(
                    "ui.settings.playback.volume_control",
                    selection: $settings.playerVolumeControlMode
                ) {
                    ForEach(PlayerVolumeControlMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Picker(
                    "ui.settings.player_appearance.screen_awake",
                    selection: $settings.playerScreenAwakeMode
                ) {
                    ForEach(PlayerScreenAwakeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            } header: {
                Text("ui.settings.playback.section.playback")
            }

            Section {
                NavigationLink {
                    EqualizerSettingsView()
                } label: {
                    LabeledContent(
                        L10n.string("ui.settings.equalizer.title"),
                        value: settings.equalizer.summary
                    )
                }

                NavigationLink {
                    AutoMixSettingsView()
                } label: {
                    LabeledContent(
                        L10n.string("ui.settings.automix.title"),
                        value: player.isAutoMixEnabled
                            ? settings.autoMix.mode.title
                            : L10n.string("ui.common.off")
                    )
                }
            } header: {
                Text("ui.settings.playback.section.audio_processing")
            }

            Section {
                Toggle(
                    "ui.settings.playback.dop.enabled",
                    isOn: $settings.doPOutputEnabled
                )
            } header: {
                Text("ui.settings.playback.dop.title")
            } footer: {
                Text("ui.settings.playback.dop.description")
            }

            Section {
                Toggle(
                    "ui.settings.playback.remember_page",
                    isOn: $settings.rememberNowPlayingPage
                )

                Toggle(
                    "ui.settings.playback.previous_restarts",
                    isOn: $settings.previousRestartsCurrentSong
                )
            } header: {
                Text("ui.settings.playback.section.behavior")
            } footer: {
                Text(
                    "ui.settings.playback.behavior.footer"
                )
            }
        }
        .navigationTitle("ui.settings.playback.title")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: settings.playerVolumeControlMode) {
            player.applyVolumeControlMode()
        }
    }
}
