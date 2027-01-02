import SwiftUI
import UIKit
import Foundation

enum SynchronizedLyricTextAlignment: Equatable {
    case leading
    case center
    case trailing

    var textAlignment: TextAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    var frameAlignment: Alignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    var horizontalAlignment: HorizontalAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    var scaleAnchor: UnitPoint {
        switch self {
        case .leading: .topLeading
        case .center: .top
        case .trailing: .topTrailing
        }
    }

    static func resolved(
        for line: LyricLine,
        duetLayoutEnabled: Bool
    ) -> SynchronizedLyricTextAlignment {
        guard duetLayoutEnabled,
              line.agent?.alignment == .flipped else {
            return .leading
        }
        return .trailing
    }
}

struct SynchronizedLyricText: View {
    static let interactionBackgroundVisualOverflow: CGFloat = 16

    private static let interactionBackgroundCornerRadius: CGFloat = 16

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.effectiveLyricsRefreshRate)
    private var effectiveLyricsRefreshRate
    @Environment(AppSettings.self) private var settings
    @Environment(PlayerStore.self) private var player

    let line: LyricLine
    let isPlaybackLine: Bool
    let isVocalActive: Bool
    let playbackFocusProgress: CGFloat?
    let fontSize: CGFloat
    let romanizationFontSize: CGFloat
    let fontWeight: LyricsFontWeight
    let alignment: SynchronizedLyricTextAlignment
    let fontScale: CGFloat
    let primaryColor: Color
    let showsTranslation: Bool
    let showsRomanization: Bool
    let includesTranslation: Bool
    let includesRomanization: Bool
    let syllableGlowEnabled: Bool?
    let reservesAnnotationSpace: Bool
    let onAnnotationHeightChange: ((CGFloat) -> Void)?
    let annotationLayoutAnimation: Animation?
    let annotationVisibilityAnimation: Animation?
    let interactionBackgroundOpacity: Double
    let visualScale: CGFloat
    let visualScaleAnimation: Animation?
    let promotedLayoutScale: CGFloat
    let layoutWidth: CGFloat?
    let motionProfile: AppleMusicLyricsMotionProfile?
    let isBackgroundVocalPresentation: Bool
    private let supplementalTextProfile:
        AppleMusicLyricsSupplementalTextProfile?

    init(
        line: LyricLine,
        isPlaybackLine: Bool,
        isVocalActive: Bool? = nil,
        playbackFocusProgress: CGFloat? = nil,
        fontSize: CGFloat,
        romanizationFontSize: CGFloat? = nil,
        fontWeight: LyricsFontWeight = .bold,
        alignment: SynchronizedLyricTextAlignment = .leading,
        fontScale: CGFloat = 1,
        primaryColor: Color = .white,
        showsTranslation: Bool = true,
        showsRomanization: Bool = true,
        includesTranslation: Bool = true,
        includesRomanization: Bool = false,
        syllableGlowEnabled: Bool? = nil,
        reservesAnnotationSpace: Bool = true,
        onAnnotationHeightChange: ((CGFloat) -> Void)? = nil,
        annotationLayoutAnimation: Animation? = nil,
        annotationVisibilityAnimation: Animation? = nil,
        interactionBackgroundOpacity: Double = 0,
        visualScale: CGFloat = 1,
        visualScaleAnimation: Animation? = nil,
        promotedLayoutScale: CGFloat = 1,
        layoutWidth: CGFloat? = nil,
        motionProfile: AppleMusicLyricsMotionProfile? = nil,
        isBackgroundVocalPresentation: Bool = false
    ) {
        self.line = line
        self.isPlaybackLine = isPlaybackLine
        self.isVocalActive = isVocalActive ?? isPlaybackLine
        self.playbackFocusProgress = playbackFocusProgress
        self.fontSize = fontSize
        let supplementalTextProfile = motionProfile == nil
            ? nil
            : AppleMusicLyricsSupplementalTextProfile.iOS26_6
        self.supplementalTextProfile = supplementalTextProfile
        self.romanizationFontSize = supplementalTextProfile == nil
            ? romanizationFontSize
                ?? max(fontSize * 0.55, 13 * fontScale)
            : UIFont.systemFont(
                ofSize: UIFont.preferredFont(
                    forTextStyle: .title3
                ).pointSize,
                weight: .bold
            ).pointSize
        self.fontWeight = fontWeight
        self.alignment = alignment
        self.fontScale = fontScale
        self.primaryColor = primaryColor
        self.showsTranslation = showsTranslation
        self.showsRomanization = showsRomanization
        self.includesTranslation = includesTranslation
        self.includesRomanization = includesRomanization
        self.syllableGlowEnabled = syllableGlowEnabled
        self.reservesAnnotationSpace = reservesAnnotationSpace
        self.onAnnotationHeightChange = onAnnotationHeightChange
        self.annotationLayoutAnimation = annotationLayoutAnimation
        self.annotationVisibilityAnimation = annotationVisibilityAnimation
        self.interactionBackgroundOpacity =
            interactionBackgroundOpacity
        self.visualScale = visualScale
        self.visualScaleAnimation = visualScaleAnimation
        self.promotedLayoutScale = promotedLayoutScale
        self.layoutWidth = layoutWidth
        self.motionProfile = motionProfile
        self.isBackgroundVocalPresentation =
            isBackgroundVocalPresentation
    }

    var body: some View {
        VStack(alignment: alignment.horizontalAlignment, spacing: 0) {
            if line.backgroundVocal?.position == .beforePrimary {
                backgroundVocalContent
                    .padding(.bottom, backgroundVocalSpacing)
            }

            primaryContent

            if line.backgroundVocal?.position == .afterPrimary {
                backgroundVocalContent
                    .padding(.top, backgroundVocalSpacing)
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
    }

    private var primaryContent: some View {
        LyricSupplementalTextLayout(
            transliterationExpansion:
                displaysRomanization ? 1 : 0,
            translationExpansion:
                displaysTranslation ? 1 : 0,
            transliterationSpacing: transliterationSpacing,
            translationSpacing: translationSpacing,
            translationBottomPadding: translationBottomPadding
        ) {
            primaryLyric
                .lyricSupplementalTextRole(.primary)

            if hasIncludedRomanization, let romanization = line.romanization {
                Text(verbatim: romanization)
                    .font(.system(size: romanizationFontSize, weight: fontWeight.swiftUIWeight))
                    .foregroundStyle(primaryColor.opacity(staticRomanizationRelativeOpacity))
                    .multilineTextAlignment(alignment.textAlignment)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
                    .opacity(displaysRomanization ? 1 : 0)
                    .offset(
                        y: supplementalVerticalOffset(
                            isShowing: displaysRomanization
                        )
                    )
                    .animation(
                        resolvedAnnotationAnimation(
                            isShowing: displaysRomanization,
                            fallback: annotationVisibilityAnimation
                        ),
                        value: displaysRomanization
                    )
                    .lyricSupplementalTextRole(.transliteration)
                    .accessibilityHidden(true)
            }

            if hasIncludedTranslation,
               let translation = normalizedTranslation {
                translationText(translation)
                    .opacity(displaysTranslation ? 1 : 0)
                    .offset(
                        y: supplementalVerticalOffset(
                            isShowing: displaysTranslation
                        )
                    )
                    .animation(
                        resolvedAnnotationAnimation(
                            isShowing: displaysTranslation,
                            fallback: annotationVisibilityAnimation
                        ),
                        value: displaysTranslation
                    )
                    .lyricSupplementalTextRole(.translation)
            }
        }
        .animation(
            resolvedAnnotationAnimation(
                isShowing: displaysRomanization,
                fallback: annotationLayoutAnimation
            ),
            value: displaysRomanization
        )
        .animation(
            resolvedAnnotationAnimation(
                isShowing: displaysTranslation,
                fallback: annotationLayoutAnimation
            ),
            value: displaysTranslation
        )
        .multilineTextAlignment(alignment.textAlignment)
        .frame(
            width: normalizedLayoutWidth,
            alignment: alignment.frameAlignment
        )
        .background(alignment: .topLeading) {
            if interactionBackgroundOpacity > 0 {
                RoundedRectangle(
                    cornerRadius:
                        Self.interactionBackgroundCornerRadius
                            / effectiveVisualScale,
                    style: .continuous
                )
                .fill(
                    .white.opacity(
                        min(
                            max(interactionBackgroundOpacity, 0),
                            1
                        )
                    )
                )
                .padding(
                    -Self.interactionBackgroundVisualOverflow
                        / effectiveVisualScale
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .scaleEffect(
            visualScale,
            anchor: alignment.scaleAnchor
        )
        .animation(
            accessibilityReduceMotion ? nil : visualScaleAnimation,
            value: visualScale
        )
        .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
    }

    @ViewBuilder
    private var backgroundVocalContent: some View {
        if let backgroundVocal = line.backgroundVocal {
            SynchronizedLyricText(
                line: backgroundVocal.lyricLine(
                    parentID: line.id,
                    agent: line.agent
                ),
                isPlaybackLine: false,
                isVocalActive: isVocalActive,
                playbackFocusProgress: nil,
                fontSize: backgroundVocalFontSize,
                romanizationFontSize:
                    backgroundVocalRomanizationFontSize,
                fontWeight: fontWeight,
                alignment: alignment,
                fontScale: fontScale,
                primaryColor: primaryColor,
                showsTranslation: showsTranslation,
                showsRomanization: false,
                includesTranslation: includesTranslation,
                includesRomanization: false,
                reservesAnnotationSpace: false,
                visualScale: backgroundVocalScale,
                visualScaleAnimation: visualScaleAnimation,
                promotedLayoutScale: promotedLayoutScale,
                layoutWidth: layoutWidth,
                motionProfile: motionProfile,
                isBackgroundVocalPresentation: true
            )
        }
    }

    private func translationText(
        _ text: String
    ) -> some View {
        Text(verbatim: text)
            .font(translationFont)
            .foregroundStyle(
                primaryColor.opacity(translationRelativeOpacity)
            )
            .multilineTextAlignment(alignment.textAlignment)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(
                maxWidth: .infinity,
                alignment: alignment.frameAlignment
            )
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.size.height
            } action: { height in
                onAnnotationHeightChange?(height)
            }
    }

    private func resolvedAnnotationAnimation(
        isShowing: Bool,
        fallback: Animation?
    ) -> Animation? {
        guard !accessibilityReduceMotion else { return nil }
        guard let motionProfile else { return fallback }
        let spring = isShowing
            ? motionProfile.supplementalTextShowSpring
            : motionProfile.supplementalTextHideSpring
        return .interpolatingSpring(
            mass: spring.mass,
            stiffness: spring.stiffness,
            damping: spring.damping,
            initialVelocity: 0
        )
    }

    private var primaryLyric: some View {
        if line.isSyllableSynced
            && isVocalActive
            && (syllableGlowEnabled ?? settings.lyricsSyllableGlowEnabled) {
            return AnyView(syllableGlowContainer)
        } else {
            return AnyView(baseLyricText)
        }
    }

    private var baseLyricText: some View {
        Text(verbatim: line.text)
            .font(primaryFont)
            .foregroundStyle(primaryColor)
            .multilineTextAlignment(alignment.textAlignment)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
    }

    /// Renders syllable-synced lines word by word, matching the reference
    /// implementation's karaoke glow: sung words are bright, the word being
    /// sung transitions from dim to bright and drives the glow radius.
    private var syllableGlowContainer: some View {
        TimelineView(
            .animation(
                minimumInterval:
                    effectiveLyricsRefreshRate.timelineMinimumInterval,
                paused: !player.isPlaying
            )
        ) { context in
            // The audio callback's published `progress` can move backwards by
            // a few milliseconds around a render boundary. Sampling the
            // playback clock at the display timestamp keeps the karaoke fill
            // monotonic and prevents the glow layer from flashing.
            let currentTime = player.estimatedProgress(at: context.date)
            let syllables = line.syllables
            let glow = stableSyllableGlowProgress(
                syllables: syllables,
                at: currentTime
            )

            syllableAttributedText(
                syllables: syllables,
                at: currentTime
            )
            .font(primaryFont)
            .multilineTextAlignment(alignment.textAlignment)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
            .compositingGroup()
            .shadow(
                color: primaryColor.opacity(
                    Double(glow) * settings.lyricsSyllableGlowIntensity
                ),
                radius: glow * settings.lyricsSyllableGlowRadius
            )
            .shadow(
                color: primaryColor.opacity(
                    Double(glow)
                        * settings.lyricsSyllableGlowIntensity
                        * 0.55
                ),
                radius: glow * settings.lyricsSyllableGlowRadius * 1.8
            )
            .transaction { transaction in
                transaction.animation = nil
            }
        }
    }

    private func syllableAttributedText(
        syllables: [LyricSyllable],
        at currentTime: TimeInterval
    ) -> Text {
        syllables.reduce(Text("")) { result, syllable in
            let progress = syllableProgress(
                syllable: syllable,
                at: currentTime
            )
            let dimOpacity = min(
                max(settings.lyricsSyllableDimOpacity, 0.1),
                0.6
            )
            let opacity = dimOpacity + Double(progress) * (1 - dimOpacity)
            return result + Text(verbatim: syllable.text)
                .foregroundStyle(primaryColor.opacity(opacity))
        }
    }

    private func syllableProgress(
        syllable: LyricSyllable,
        at currentTime: TimeInterval
    ) -> CGFloat {
        guard syllable.endTime > syllable.startTime else {
            return currentTime >= syllable.startTime ? 1 : 0
        }
        let progress =
            (currentTime - syllable.startTime)
            / (syllable.endTime - syllable.startTime)
        return CGFloat(min(max(progress, 0), 1))
    }

    private func activeSyllableGlowProgress(
        syllables: [LyricSyllable],
        at currentTime: TimeInterval
    ) -> CGFloat {
        for syllable in syllables
        where currentTime >= syllable.startTime
            && currentTime < syllable.endTime {
            return syllableProgress(
                syllable: syllable,
                at: currentTime
            )
        }
        return 0
    }

    /// Keeps the glow layer mounted while the current line is being sung.
    /// A tiny envelope bridges authored gaps and timestamp jitter, so the
    /// shadow does not disappear and reappear between adjacent syllables.
    private func stableSyllableGlowProgress(
        syllables: [LyricSyllable],
        at currentTime: TimeInterval
    ) -> CGFloat {
        guard !syllables.isEmpty else { return 0 }
        let active = activeSyllableGlowProgress(
            syllables: syllables,
            at: currentTime
        )
        if active > 0 {
            return max(active, 0.08)
        }

        let nearestDistance = syllables.reduce(
            TimeInterval.greatestFiniteMagnitude
        ) { distance, syllable in
            let distanceToSyllable: TimeInterval
            if currentTime < syllable.startTime {
                distanceToSyllable = syllable.startTime - currentTime
            } else if currentTime > syllable.endTime {
                distanceToSyllable = currentTime - syllable.endTime
            } else {
                distanceToSyllable = 0
            }
            return min(distance, distanceToSyllable)
        }
        let bridgeDuration: TimeInterval = 0.08
        guard nearestDistance < bridgeDuration else { return 0 }
        return CGFloat(
            max(0.02, 0.08 * (1 - nearestDistance / bridgeDuration))
        )
    }

    private var supplementalFocusProgress: Double {
        if isVocalActive && !isPlaybackLine,
           line.agent?.alignment == .flipped { return 1 }
        if let playbackFocusProgress {
            return Double(min(max(playbackFocusProgress, 0), 1))
        }
        return isPlaybackLine ? 1 : 0
    }

    private var primaryFont: Font {
        .system(size: fontSize, weight: fontWeight.swiftUIWeight)
    }

    private var customTranslationFontSize: CGFloat {
        max(
            CGFloat(settings.lyricsFontSize * settings.lyricsTranslationFontScale) * fontScale,
            13 * fontScale
        )
    }

    private var translationFont: Font {
        guard supplementalTextProfile != nil else {
            return .system(
                size: customTranslationFontSize,
                weight: fontWeight.swiftUIWeight
            )
        }
        if isBackgroundVocalPresentation {
            let coefficient = motionProfile?
                .translationBackgroundVocalsFontCoefficient ?? 0.36
            let backgroundCoefficient = motionProfile?
                .backgroundVocalsFontCoefficient ?? 0.63
            return .system(
                size: max(
                    fontSize
                        * CGFloat(coefficient / backgroundCoefficient),
                    11
                ),
                weight: .bold
            )
        }
        return displaysRomanization
            ? .callout.bold()
            : .title3.bold()
    }

    private var backgroundVocalSpacing: CGFloat {
        CGFloat(motionProfile?.backgroundVocalsTopSpacing ?? 10)
    }

    private var backgroundVocalFontSize: CGFloat {
        fontSize
            * CGFloat(motionProfile?.backgroundVocalsFontCoefficient ?? 0.63)
    }

    private var backgroundVocalRomanizationFontSize: CGFloat {
        fontSize
            * CGFloat(
                motionProfile?
                    .transliterationBackgroundVocalsFontCoefficient
                    ?? 0.27
            )
    }

    private var backgroundVocalScale: CGFloat {
        let relativeScale = isPlaybackLine
            ? 1
            : CGFloat(
                motionProfile?.backgroundVocalsDeselectedScale ?? 0.9
            )
        return visualScale * relativeScale
    }

    private var normalizedTranslation: String? {
        guard let translation = line.translation?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !translation.isEmpty else {
            return nil
        }
        let original = line.text.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard translation.compare(
            original,
            options: [.caseInsensitive]
        ) != .orderedSame else {
            return nil
        }
        return translation
    }

    private var hasIncludedTranslation: Bool {
        includesTranslation
            && normalizedTranslation != nil
    }

    private var hasIncludedRomanization: Bool {
        includesRomanization
            && line.romanization != nil
    }

    private var displaysTranslation: Bool {
        settings.lyricsTranslationEnabled
            && showsTranslation
            && hasIncludedTranslation
    }

    private var displaysRomanization: Bool {
        settings.lyricsRomanizationEnabled
            && showsRomanization
            && hasIncludedRomanization
    }

    private var transliterationSpacing: CGFloat {
        CGFloat(
            supplementalTextProfile?.transliterationSpacing
                ?? LyricAnnotationMetrics.verticalSpacing
        )
    }

    private var translationSpacing: CGFloat {
        CGFloat(
            supplementalTextProfile?.translationSpacing
                ?? LyricAnnotationMetrics.verticalSpacing
        )
    }

    private var translationBottomPadding: CGFloat {
        CGFloat(
            supplementalTextProfile?.translationBottomPadding ?? 0
        )
    }

    private func supplementalVerticalOffset(
        isShowing: Bool
    ) -> CGFloat {
        guard !isShowing else { return 0 }
        return CGFloat(
            supplementalTextProfile?.hiddenVerticalOffset ?? 0
        )
    }

    private var staticRomanizationRelativeOpacity: Double {
        motionProfile == nil
            ? settings.lyricsRomanizationOpacity
            : translationRelativeOpacity
    }

    private var translationRelativeOpacity: Double {
        if let focusOpacityEndpoints {
            return focusOpacityEndpoints.relativeUpcomingOpacity(
                at: supplementalFocusProgress
            )
        }
        return settings.lyricsTranslationOpacity
    }

    private var focusOpacityEndpoints: LyricFocusOpacityEndpoints? {
        guard let motionProfile else { return nil }
        if colorSchemeContrast == .increased {
            return LyricFocusOpacityEndpoints(
                deselected:
                    motionProfile.increasedContrastDeselectedTextOpacity,
                selected:
                    motionProfile.increasedContrastSelectedTextOpacity,
                selectedUpcoming:
                    motionProfile
                        .increasedContrastSelectedUpcomingTextOpacity
            )
        }
        return LyricFocusOpacityEndpoints(
            deselected: motionProfile.deselectedTextOpacity,
            selected: motionProfile.selectedTextOpacity,
            selectedUpcoming: motionProfile.selectedUpcomingTextOpacity
        )
    }

    private var effectivePromotedLayoutScale: CGFloat {
        guard promotedLayoutScale.isFinite else { return 1 }
        return max(promotedLayoutScale, 1)
    }

    private var effectiveVisualScale: CGFloat {
        guard visualScale.isFinite else { return 1 }
        return max(visualScale, 1)
    }

    private var normalizedLayoutWidth: CGFloat? {
        layoutWidth.map {
            $0 / effectivePromotedLayoutScale
        }
    }
}

private struct LyricFocusOpacityEndpoints: Equatable, Sendable {
    let deselected: Double
    let selected: Double
    let selectedUpcoming: Double

    func relativeUpcomingOpacity(at progress: Double) -> Double {
        let progress = Self.unitProgress(progress)
        let outerOpacity = Self.interpolate(
            from: deselected,
            to: selected,
            progress: progress
        )
        let absoluteUpcomingOpacity = Self.interpolate(
            from: deselected,
            to: selectedUpcoming,
            progress: progress
        )
        guard outerOpacity > 0 else { return 0 }
        return Self.unitProgress(absoluteUpcomingOpacity / outerOpacity)
    }

    private static func interpolate(
        from start: Double,
        to end: Double,
        progress: Double
    ) -> Double {
        start + (end - start) * progress
    }

    private static func unitProgress(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }
}
