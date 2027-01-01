import SwiftUI

struct LyricsContentSettingsView: View {
    @Environment(AppSettings.self) private var settings

    private var usesCustomAppleMusicPresentation: Bool {
        settings.lyricsStyle == .appleMusic
            && !settings.appleMusicLyrics.usesAppleMusic26Motion
    }

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                Toggle(
                    "ui.settings.lyrics.content.show_romanization",
                    isOn: $settings.lyricsRomanizationEnabled
                )

                Toggle(
                    "ui.settings.lyrics.content.show_translation",
                    isOn: $settings.lyricsTranslationEnabled
                )

                if usesCustomAppleMusicPresentation,
                   settings.lyricsRomanizationEnabled {
                    Picker(
                        "ui.settings.lyrics.content.romanization_display_range",
                        selection:
                            $settings
                                .lyricsRomanizationDisplayMode
                    ) {
                        ForEach(
                            LyricsTranslationDisplayMode.allCases
                        ) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                }

                if usesCustomAppleMusicPresentation,
                   settings.lyricsTranslationEnabled {
                    Picker(
                        "ui.settings.lyrics.content.translation_display_range",
                        selection:
                            $settings
                                .lyricsTranslationDisplayMode
                    ) {
                        ForEach(
                            LyricsTranslationDisplayMode.allCases
                        ) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                }
            } header: {
                Text("ui.settings.lyrics.content.section.translation_pronunciation")
            }

            if usesCustomAppleMusicPresentation,
               settings.lyricsRomanizationEnabled {
                Section {
                    valueSlider(
                        title: L10n.string("ui.settings.lyrics.content.romanization_size"),
                        value: $settings.lyricsRomanizationFontScale,
                        range: 0.5...0.8,
                        step: 0.05,
                        valueText:
                            L10n.percent(settings.lyricsRomanizationFontScale)
                    )

                    valueSlider(
                        title: L10n.string("ui.settings.lyrics.content.romanization_brightness"),
                        value: $settings.lyricsRomanizationOpacity,
                        range: 0.4...0.9,
                        step: 0.05,
                        valueText:
                            L10n.percent(settings.lyricsRomanizationOpacity)
                    )
                } header: {
                    Text("ui.settings.lyrics.content.section.romanization_style")
                }
            }

            if usesCustomAppleMusicPresentation,
               settings.lyricsTranslationEnabled {
                Section {
                    valueSlider(
                        title: L10n.string("ui.settings.lyrics.content.translation_size"),
                        value: $settings.lyricsTranslationFontScale,
                        range: 0.5...0.8,
                        step: 0.05,
                        valueText:
                            L10n.percent(settings.lyricsTranslationFontScale)
                    )

                    valueSlider(
                        title: L10n.string("ui.settings.lyrics.content.translation_brightness"),
                        value: $settings.lyricsTranslationOpacity,
                        range: 0.4...0.9,
                        step: 0.05,
                        valueText:
                            L10n.percent(settings.lyricsTranslationOpacity)
                    )
                } header: {
                    Text("ui.settings.lyrics.content.section.translation_style")
                }
            }

            Section {
                Text("ui.offline.lyrics.sources")
                    .foregroundStyle(.secondary)
            } header: {
                Text("ui.settings.lyrics.content.section.source")
            }

            Section {
                Toggle(
                    "ui.settings.lyrics.content.duet_layout",
                    isOn: $settings.lyricsDuetLayoutEnabled
                )
            } header: {
                Text("ui.settings.lyrics.content.section.performer_layout")
            } footer: {
                Text("ui.settings.lyrics.content.duet_layout.footer")
            }
        }
        .navigationTitle("ui.settings.lyrics.content.title")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func valueSlider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        valueText: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent(title, value: valueText)
            Slider(value: value, in: range, step: step)
                .accessibilityLabel(title)
                .accessibilityValue(valueText)
        }
    }
}
