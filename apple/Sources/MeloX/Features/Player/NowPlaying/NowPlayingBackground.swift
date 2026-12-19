import SwiftUI

struct NowPlayingBackground: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion)
    private var accessibilityReduceMotion
    @Environment(\.displayScale) private var displayScale

    let artworkURL: URL?
    let beatTimeline: PlaybackBeatTimeline?
    let isBehindLyrics: Bool

    @State private var flowingLightPalette:
        ArtworkFlowingLightPalette

    init(
        artworkURL: URL?,
        beatTimeline: PlaybackBeatTimeline?,
        isBehindLyrics: Bool
    ) {
        self.artworkURL = artworkURL
        self.beatTimeline = beatTimeline
        self.isBehindLyrics = isBehindLyrics
        _flowingLightPalette = State(
            initialValue:
                ArtworkAccentColorProvider
                    .cachedDetailAssets(
                        for: artworkURL
                    )?
                    .flowingLightPalette
                    ?? .fallback
        )
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black

                backgroundContent(in: proxy.size)
                    .transition(.opacity)

                if backgroundVeilOpacity > 0 {
                    Color.black.opacity(backgroundVeilOpacity)
                }

                if !legibilityGradientColors.isEmpty {
                    LinearGradient(
                        colors: legibilityGradientColors,
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .frame(
                width: proxy.size.width,
                height: proxy.size.height
            )
            .clipped()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .animation(
            accessibilityReduceMotion
                ? nil
                : .easeInOut(duration: 0.55),
            value: settings.playerBackgroundStyle
        )
        .task(id: paletteTaskID) {
            await loadFlowingLightPalette()
        }
    }

    @ViewBuilder
    private func backgroundContent(
        in size: CGSize
    ) -> some View {
        switch settings.playerBackgroundStyle {
        case .appleMusicBackdrop:
            NowPlayingAppleMusicBackground(
                artworkURL: artworkURL,
                isBehindLyrics: isBehindLyrics,
                motionIntensity:
                    settings.playerBackgroundMotionIntensity,
                saturation:
                    settings.playerBackgroundSaturation,
                audioResponseEnabled:
                    settings
                        .playerBackgroundAudioResponseEnabled,
                renderQuality:
                    settings.playerBackgroundRenderQuality
            )
            .frame(
                width: size.width,
                height: size.height
            )

        case .flowingLight:
            NowPlayingFlowingLightBackground(
                size: size,
                palette: flowingLightPalette,
                beatTimeline: beatTimeline,
                motionIntensity:
                    settings.playerBackgroundMotionIntensity,
                saturation:
                    settings.playerBackgroundSaturation,
                beatEffectsEnabled:
                    settings
                        .playerBackgroundBeatEffectsEnabled,
                renderQuality:
                    settings.playerBackgroundRenderQuality
            )
            .frame(
                width: size.width,
                height: size.height
            )

        case .blurredArtwork:
            blurredArtworkBackground(in: size)
        }
    }

    @ViewBuilder
    private func blurredArtworkBackground(
        in size: CGSize
    ) -> some View {
        let blur = max(CGFloat(settings.playerBackgroundBlur), 0)
        let scale = max(displayScale, 1)
        let longestPixelEdge = max(size.width * scale, size.height * scale, 1)
        let downscale: CGFloat = blur > 2
            ? min(360 / longestPixelEdge, 1)
            : 1
        let renderWidth = max((size.width * downscale).rounded(.up), 1)
        let renderHeight = max((size.height * downscale).rounded(.up), 1)
        let effectiveBlur = blur * downscale

        let artworkLayer = LocalArtworkView(url: artworkURL) {
            Color.black
        }
        .frame(
            width: renderWidth,
            height: renderHeight
        )
        .clipped()
        .scaleEffect(1.35)
        .blur(radius: effectiveBlur, opaque: true)
        .saturation(settings.playerBackgroundSaturation)
        .frame(width: renderWidth, height: renderHeight)
        .clipped()

        if downscale < 0.999 {
            artworkLayer
                .drawingGroup(opaque: true)
                .scaleEffect(
                    x: size.width / renderWidth,
                    y: size.height / renderHeight
                )
                .frame(width: size.width, height: size.height)
        } else {
            artworkLayer
        }
    }

    private var backgroundVeilOpacity: Double {
        switch settings.playerBackgroundStyle {
        case .appleMusicBackdrop:
            0
        case .flowingLight:
            0.02
        case .blurredArtwork:
            0.10
        }
    }

    private var legibilityGradientColors: [Color] {
        switch settings.playerBackgroundStyle {
        case .appleMusicBackdrop:
            []
        case .flowingLight:
            [
                .black.opacity(0.015),
                .black.opacity(0.05),
                .black.opacity(0.36),
            ]
        case .blurredArtwork:
            [
                .black.opacity(0.04),
                .black.opacity(0.12),
                .black.opacity(0.48),
            ]
        }
    }

    private var paletteTaskID:
        NowPlayingBackgroundPaletteTaskID {
        NowPlayingBackgroundPaletteTaskID(
            artworkURL: artworkURL,
            usesFlowingLight:
                settings.playerBackgroundStyle
                    == .flowingLight
        )
    }

    private func loadFlowingLightPalette() async {
        guard settings.playerBackgroundStyle
            == .flowingLight else {
            return
        }
        let assets =
            await ArtworkAccentColorProvider
                .shared
                .detailAssets(
                    for: artworkURL,
                    fallbackPrefersDarkAppearance: true
                )
        guard !Task.isCancelled,
              assets.flowingLightPalette
                != flowingLightPalette else {
            return
        }
        withAnimation(
            accessibilityReduceMotion
                ? nil
                : .easeInOut(duration: 0.8)
        ) {
            flowingLightPalette =
                assets.flowingLightPalette
        }
    }
}

private struct NowPlayingBackgroundPaletteTaskID:
    Equatable {
    let artworkURL: URL?
    let usesFlowingLight: Bool
}
