import SwiftUI
import UIKit

struct SystemPlaybackSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PlayerStore.self) private var player
    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                Toggle("ui.settings.system_favorite.enabled", isOn: $settings.systemFavoriteCommandEnabled)
            } footer: {
                Text("ui.settings.system_favorite.footer")
            }

            Section {
                Toggle(
                    "ui.settings.system_lyrics.enabled",
                    isOn: $settings.systemNowPlayingLyricsEnabled
                )

                if settings.systemNowPlayingLyricsEnabled {
                    LabeledContent("ui.settings.system_lyrics.title_format") {
                        formatField(
                            L10n.string("ui.settings.system_lyrics.title_format"),
                            text:
                                $settings
                                    .systemNowPlayingLyricsTitleFormat
                        )
                    }

                    LabeledContent("ui.settings.system_lyrics.subtitle_format") {
                        formatField(
                            L10n.string("ui.settings.system_lyrics.subtitle_format"),
                            text:
                                $settings
                                    .systemNowPlayingLyricsSubtitleFormat
                        )
                    }
                }
            } header: {
                Text("ui.settings.system_lyrics.now_playing.section")
            } footer: {
                Text("ui.settings.system_lyrics.now_playing.footer")
            }

            Section {
                Text("ui.settings.lyrics_format.footer")
                    .foregroundStyle(.secondary)
            } header: {
                Text("ui.settings.lyrics_format.section")
            }
        }
        .navigationTitle("ui.settings.catalog.system_lyrics.title")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: settings.systemNowPlayingLyricsEnabled) {
            player.applySystemNowPlayingLyricsPreference()
        }
        .onChange(of: settings.systemNowPlayingLyricsTitleFormat) {
            player.applySystemNowPlayingLyricsPreference()
        }
        .onChange(of: settings.systemNowPlayingLyricsSubtitleFormat) {
            player.applySystemNowPlayingLyricsPreference()
        }
    }

    private func formatField(
        _ title: String,
        text: Binding<String>
    ) -> some View {
        TextField(title, text: text)
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
    }
}
