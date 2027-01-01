import SwiftUI

struct WatchLyricsSettingsView: View {
    @AppStorage(WatchPreferenceKey.showsTranslation)
    private var showsTranslation = true
    @AppStorage(WatchPreferenceKey.showsRomanization)
    private var showsRomanization = false
    @AppStorage(WatchPreferenceKey.lyricAdvanceTime)
    private var advanceTime = 0.2
    @AppStorage(WatchPreferenceKey.lyricBlurIntensity)
    private var blurIntensity = 0.8
    @AppStorage(WatchPreferenceKey.lyricDistanceBlurScale)
    private var distanceBlurScale = 1.05
    @AppStorage(WatchPreferenceKey.lyricCurrentLineScale)
    private var currentLineScale = 1.02
    @AppStorage(WatchPreferenceKey.lyricHighRefreshRate)
    private var refreshRateRawValue = WatchLyricsRefreshRate.smooth.rawValue
    @AppStorage(WatchPreferenceKey.lyricDimAmount)
    private var dimAmount = 1.0
    @AppStorage(WatchPreferenceKey.lyricFocusPosition)
    private var focusPosition = 0.25
    @AppStorage(WatchPreferenceKey.lyricUniformBrowsingDimming)
    private var usesUniformBrowsingDimming = true
    @AppStorage(WatchPreferenceKey.lyricRomanizationFontScale)
    private var romanizationFontScale = 0.65
    @AppStorage(WatchPreferenceKey.lyricRomanizationOpacity)
    private var romanizationOpacity = 0.9

    var body: some View {
        Form {
            Section("ui.settings.lyrics.content.section.translation_pronunciation") {
                Toggle("ui.settings.lyrics.content.show_romanization", isOn: $showsRomanization)
                Toggle("ui.settings.lyrics.content.show_translation", isOn: $showsTranslation)
                    .accessibilityIdentifier("watch-translation")
            }

            if showsRomanization {
                Section("ui.settings.lyrics.content.section.romanization_style") {
                    LabeledContent(
                        "ui.settings.lyrics.content.romanization_size",
                        value: romanizationFontScale.formatted(
                            .percent.precision(.fractionLength(0)).locale(L10n.locale)
                        )
                    )
                    Slider(value: $romanizationFontScale, in: 0.45...0.85)
                        .accessibilityLabel("ui.settings.lyrics.content.romanization_size")

                    LabeledContent(
                        "ui.settings.lyrics.content.romanization_brightness",
                        value: romanizationOpacity.formatted(
                            .percent.precision(.fractionLength(0)).locale(L10n.locale)
                        )
                    )
                    Slider(value: $romanizationOpacity, in: 0.4...1)
                        .accessibilityLabel("ui.settings.lyrics.content.romanization_brightness")
                }
            }

            Section("ui.settings.lyrics.animation.section.performance") {
                Picker("ui.settings.lyrics.animation.refresh_rate", selection: $refreshRateRawValue) {
                    ForEach(WatchLyricsRefreshRate.allCases) { rate in
                        Text(rate.title).tag(rate.rawValue)
                    }
                }
            }

            Section("ui.settings.lyrics.appearance.title") {
                LabeledContent(
                    "ui.settings.lyrics.appearance.base_blur",
                    value: blurIntensity.formatted(
                        .percent.precision(.fractionLength(0)).locale(L10n.locale)
                    )
                )
                Slider(value: $blurIntensity, in: 0...1.5)
                    .accessibilityLabel("ui.settings.lyrics.appearance.base_blur")

                LabeledContent(
                    "ui.settings.lyrics.appearance.distance_blur_scale",
                    value: distanceBlurScale.formatted(
                        .percent.precision(.fractionLength(0)).locale(L10n.locale)
                    )
                )
                Slider(value: $distanceBlurScale, in: 0...1.5)
                    .accessibilityLabel("ui.settings.lyrics.appearance.distance_blur_scale")

                LabeledContent(
                    "ui.settings.lyrics.appearance.unfocused_dimming",
                    value: dimAmount.formatted(
                        .percent.precision(.fractionLength(0)).locale(L10n.locale)
                    )
                )
                Slider(value: $dimAmount, in: 0...1)
                    .accessibilityLabel("ui.settings.lyrics.appearance.unfocused_dimming")

                Toggle(
                    "ui.settings.lyrics.appearance.uniform_dimming_browsing",
                    isOn: $usesUniformBrowsingDimming
                )

                LabeledContent(
                    "ui.settings.lyrics.appearance.current_line_scale",
                    value: currentLineScale.formatted(
                        .number.precision(.fractionLength(2)).locale(L10n.locale)
                    )
                )
                Slider(value: $currentLineScale, in: 1...1.15)
                    .accessibilityLabel("ui.settings.lyrics.appearance.current_line_scale")

                LabeledContent(
                    "ui.settings.lyrics.appearance.focus_vertical_position",
                    value: L10n.format(
                        "ui.watch.lyrics.focus_from_top",
                        focusPosition.formatted(
                            .percent.precision(.fractionLength(0)).locale(L10n.locale)
                        )
                    )
                )
                Slider(value: $focusPosition, in: 0.12...0.5)
                    .accessibilityLabel("ui.settings.lyrics.appearance.focus_vertical_position")
            }

            Section("ui.settings.lyrics.interaction.section.sync") {
                LabeledContent(
                    "ui.settings.lyrics.interaction.advance_time",
                    value: L10n.format("ui.common.seconds_two_decimals", advanceTime)
                )
                Slider(value: $advanceTime, in: -0.5...0.8, step: 0.05)
                    .accessibilityLabel("ui.settings.lyrics.interaction.advance_time")
            }
        }
        .navigationTitle("ui.settings.lyrics.title")
    }
}
