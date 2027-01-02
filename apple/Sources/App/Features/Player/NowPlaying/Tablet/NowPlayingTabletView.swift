import SwiftUI

struct NowPlayingTabletView: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(AppSettings.self) private var settings
    @State private var controlsHeight = NowPlayingTabletLayout.initialControlsHeight

    @Binding var page: NowPlayingPage
    let pageTransition: NowPlayingTransitionCoordinator
    let song: Song
    let hasDisplayDivision: Bool
    let lyrics: [LyricLine]
    let lyricError: String?
    let highlightedLyricID: LyricLine.ID?
    let artworkNamespace: Namespace.ID
    let onDismiss: () -> Void
    let onLyricsContentPrepared: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            #if compiler(>=6.4)
            if #available(iOS 27.1, *), hasDisplayDivision {
                NowPlayingAdaptiveView(
                    page: $page,
                    pageTransition: pageTransition,
                    song: song,
                    lyrics: lyrics,
                    lyricError: lyricError,
                    highlightedLyricID: highlightedLyricID,
                    artworkNamespace: artworkNamespace,
                    onDismiss: onDismiss,
                    onLyricsContentPrepared: onLyricsContentPrepared
                )
            } else {
                standardPlayerSurface
            }
            #else
            standardPlayerSurface
            #endif
        }
    }

    private var standardPlayerSurface: some View {
        GeometryReader { proxy in
            let layout = NowPlayingTabletLayout(viewport: proxy.size, controlsHeight: controlsHeight)

            standardPlayer(layout: layout)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .clipped()
        }
        .transition(.opacity)
    }

    private func standardPlayer(layout: NowPlayingTabletLayout) -> some View {
        ZStack(alignment: .topLeading) {
            ScrollView {
                NowPlayingTabletPlayerColumn(song: song, layout: layout, controlsHeight: $controlsHeight)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .frame(width: layout.playerWidth, height: layout.playerViewportHeight)
            .offset(
                x: page == .artwork ? layout.centeredPlayerLeading : layout.playerLeading,
                y: NowPlayingTabletLayout.chromeHeight
            )
            .animation(
                accessibilityReduceMotion ? nil : NowPlayingPageTransition.motion.artworkResize.animation,
                value: page
            )

            NowPlayingTabletPanels(
                pageTransition: pageTransition,
                song: song,
                lyrics: lyrics,
                lyricError: lyricError,
                highlightedLyricID: highlightedLyricID,
                artworkNamespace: artworkNamespace,
                focusAnchorOffset: layout.lyricsFocusAnchorOffset,
                onLyricsContentPrepared: onLyricsContentPrepared
            )
            .frame(width: layout.panelWidth, height: layout.contentHeight)
            .offset(x: layout.panelLeading, y: NowPlayingTabletLayout.chromeHeight)
            .allowsHitTesting(page != .artwork)
            .accessibilityHidden(page == .artwork)

            chrome
        }
    }

    private var chrome: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: onDismiss) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .playerGlass(in: Circle())
                .accessibilityLabel("ui.player.collapse")
                .accessibilityIdentifier("tablet-player-collapse")

                Spacer()
            }
            .frame(height: NowPlayingTabletLayout.chromeHeight)

            Spacer(minLength: 0)

            MusicGlassGroup(spacing: 12) {
                HStack(spacing: 12) {
                    if settings.floatingLyrics.showsPlayerButton {
                        FloatingLyricsButton()
                    } else if settings.floatingLyrics.usesAirPlaySlot {
                        AudioRoutePicker().frame(width: 44, height: 44)
                    }

                    if page == .lyrics {
                        if lyrics.contains(where: { $0.hasTranslation || $0.hasRomanization }) {
                            NowPlayingLyricsLanguageButton(
                                hasTranslations: lyrics.contains(where: \.hasTranslation),
                                hasRomanizations: lyrics.contains(where: \.hasRomanization)
                            )
                        }

                    }

                    Spacer(minLength: 0)

                    NowPlayingTabletPageSwitcher(page: $page)
                }
            }
            .frame(height: NowPlayingTabletLayout.bottomBarHeight)
        }
        .padding(.horizontal, 20)
        .foregroundStyle(.white)
    }
}
