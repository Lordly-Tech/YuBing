import SwiftUI

struct NowPlayingLandscapeView: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @EnvironmentObject private var player: AudioPlayerController
    @Environment(AppSettings.self) private var settings

    @Binding var page: NowPlayingPage
    @Binding var showsSleepTimer: Bool

    let song: NowPlayingSong
    let lyrics: [LyricLine]
    let lyricError: String?
    let highlightedLyricID: LyricLine.ID?
    let artworkNamespace: Namespace.ID
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            dismissalHandle

            GeometryReader { proxy in
                let artworkSide = min(
                    proxy.size.height * 0.51,
                    proxy.size.width * 0.43,
                    410
                )

                HStack(spacing: landscapeSpacing(for: proxy.size.width)) {
                    VStack(spacing: 4) {
                        artwork(side: artworkSide)
                        NowPlayingProgressControl(song: song)
                        NowPlayingTransportControls()
                        if proxy.size.height >= 475 {
                            NowPlayingVolumeControl()
                        }
                    }
                    .frame(width: proxy.size.width * 0.43)
                    .frame(maxHeight: .infinity)

                    rightPanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: 1_100, maxHeight: .infinity)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 20)
        .safeAreaPadding(.top, 2)
        .safeAreaPadding(.bottom, 8)
    }

    private var dismissalHandle: some View {
        Button(action: onDismiss) {
            Capsule()
                .fill(Color.primary.opacity(0.52))
                .frame(width: 38, height: 5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(height: 28)
        .accessibilityLabel("收起播放器")
        .accessibilityHint("轻点收起，或向下拖动播放器")
    }

    private func artwork(side: CGFloat) -> some View {
        ArtworkImage(data: song.artworkData, cornerRadius: 12)
            .frame(width: side, height: side)
            .scaleEffect(player.isPlaying || !settings.shrinksPausedArtwork ? 1 : 0.9)
            .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
            .animation(.smooth(duration: 0.45), value: player.isPlaying)
            .contentShape(.rect)
            .onTapGesture(perform: toggleArtworkDetails)
            .accessibilityElement()
            .accessibilityLabel(page == .details ? "返回封面" : "查看歌曲资料")
            .accessibilityHint("轻点切换封面和歌曲资料")
            .accessibilityAction { toggleArtworkDetails() }
    }

    private var rightPanel: some View {
        VStack(spacing: 0) {
            songHeader

            pageContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            NowPlayingPageSelector(page: $page)
        }
    }

    private var songHeader: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(song.name)
                    .font(.headline)
                    .lineLimit(1)

                Text(song.artistText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            NowPlayingSongActions(
                song: song,
                showsSleepTimer: $showsSleepTimer,
                isShowingDetails: page == .details,
                onToggleDetails: toggleArtworkDetails
            )
        }
        .frame(height: 52)
    }

    @ViewBuilder
    private var pageContent: some View {
        switch page {
        case .artwork:
            VStack(alignment: .leading, spacing: 8) {
                Text(song.albumText)
                    .font(.title2.bold())
                    .lineLimit(2)
                Text(song.item.fileExtension.uppercased())
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .details:
            NowPlayingSongDetailsPage(
                song: song,
                showsSleepTimer: $showsSleepTimer,
                showsArtworkToggle: false,
                artworkNamespace: artworkNamespace,
                onShowArtwork: toggleArtworkDetails
            )
        case .lyrics:
            lyricsContent
                .transition(.opacity)
        case .queue:
            NowPlayingQueuePage()
                .transition(.opacity)
        }
    }

    private var lyricsContent: some View {
        NowPlayingLyricsPage(
            song: song,
            lyrics: lyrics,
            untimedText: player.currentMetadata.lyrics?.untimedText,
            errorMessage: lyricError,
            highlightedLyricID: highlightedLyricID,
            presentation: .landscape,
            artworkNamespace: artworkNamespace,
            showsSleepTimer: $showsSleepTimer,
            onShowDetails: { page = .details }
        )
    }

    private func landscapeSpacing(for width: CGFloat) -> CGFloat {
        min(max(width * 0.035, 18), 38)
    }

    private func toggleArtworkDetails() {
        withAnimation(accessibilityReduceMotion ? nil : .smooth(duration: 0.3)) {
            page = page == .details ? .artwork : .details
        }
    }
}
