import SwiftUI

struct NowPlayingLyricsLanguageButton: View {
    @Environment(AppSettings.self) private var settings

    let hasTranslations: Bool
    let hasRomanizations: Bool

    var body: some View {
        @Bindable var settings = settings

        Menu {
            if hasBoth {
                // Both available: show as mutually exclusive choices.
                Button {
                    settings.lyricsTranslationEnabled = true
                    settings.lyricsRomanizationEnabled = false
                } label: {
                    Label(
                        L10n.string("ui.lyrics.show_translation"),
                        systemImage: settings.lyricsTranslationEnabled
                            ? "checkmark"
                            : "character.book.closed"
                    )
                }

                Button {
                    settings.lyricsRomanizationEnabled = true
                    settings.lyricsTranslationEnabled = false
                } label: {
                    Label(
                        L10n.string("ui.settings.lyrics.content.show_romanization"),
                        systemImage: settings.lyricsRomanizationEnabled
                            ? "checkmark"
                            : "textformat.abc"
                    )
                }

                Divider()

                Button {
                    settings.lyricsTranslationEnabled = false
                    settings.lyricsRomanizationEnabled = false
                } label: {
                    Label(
                        L10n.string("ui.lyrics.annotations_hidden"),
                        systemImage: hasEnabledAnnotation ? "" : "checkmark"
                    )
                }
            } else {
                if hasRomanizations {
                    Toggle(
                        "ui.settings.lyrics.content.show_romanization",
                        isOn: $settings.lyricsRomanizationEnabled
                    )
                }

                if hasTranslations {
                    Toggle(
                        "ui.lyrics.show_translation",
                        isOn: $settings.lyricsTranslationEnabled
                    )
                }
            }
        } label: {
            Image(systemName: annotationButtonSystemImage)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(
                    .white.opacity(hasEnabledAnnotation ? 0.18 : 0.1),
                    in: .circle
                )
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("ui.settings.lyrics.content.section.translation_pronunciation")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(accessibilityHint)
    }

    private var hasBoth: Bool {
        hasTranslations && hasRomanizations
    }

    private var hasEnabledAnnotation: Bool {
        (hasRomanizations && settings.lyricsRomanizationEnabled)
            || (hasTranslations && settings.lyricsTranslationEnabled)
    }

    private var annotationButtonSystemImage: String {
        if settings.lyricsRomanizationEnabled, hasRomanizations {
            return "textformat.abc"
        }
        if settings.lyricsTranslationEnabled, hasTranslations {
            return "character.book.closed.fill"
        }
        return "translate"
    }

    private var accessibilityValue: String {
        var enabled: [String] = []
        if hasRomanizations && settings.lyricsRomanizationEnabled {
            enabled.append(L10n.string("ui.lyrics.romanization"))
        }
        if hasTranslations && settings.lyricsTranslationEnabled {
            enabled.append(L10n.string("ui.lyrics.translation"))
        }
        guard !enabled.isEmpty else {
            return L10n.string("ui.lyrics.annotations_hidden")
        }
        return enabled.joined(separator: L10n.string("ui.common.list_separator"))
    }

    private var accessibilityHint: String {
        L10n.string("ui.lyrics.annotation_hint")
    }
}
