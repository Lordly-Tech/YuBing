import Foundation
import SwiftUI

enum NowPlayingLyricsPresentation: Equatable {
    case portrait
    case landscape
}

struct NowPlayingLyricsPage: View {
    @Environment(AppSettings.self) private var settings

    let song: NowPlayingSong
    let lyrics: [LyricLine]
    let untimedText: String?
    let errorMessage: String?
    let highlightedLyricID: LyricLine.ID?
    let presentation: NowPlayingLyricsPresentation
    let artworkNamespace: Namespace.ID
    @Binding var showsSleepTimer: Bool
    let onShowDetails: (() -> Void)?

    init(
        song: NowPlayingSong,
        lyrics: [LyricLine],
        untimedText: String? = nil,
        errorMessage: String?,
        highlightedLyricID: LyricLine.ID?,
        presentation: NowPlayingLyricsPresentation = .portrait,
        artworkNamespace: Namespace.ID,
        showsSleepTimer: Binding<Bool>,
        onShowDetails: (() -> Void)? = nil
    ) {
        self.song = song
        self.lyrics = lyrics
        self.untimedText = untimedText
        self.errorMessage = errorMessage
        self.highlightedLyricID = highlightedLyricID
        self.presentation = presentation
        self.artworkNamespace = artworkNamespace
        _showsSleepTimer = showsSleepTimer
        self.onShowDetails = onShowDetails
    }

    var body: some View {
        VStack(spacing: presentation == .portrait ? 18 : 0) {
            if presentation == .portrait {
                songHeader
            }

            lyricsContent
                .transition(.opacity)
        }
        .padding(.bottom, presentation == .portrait ? 12 : 0)
    }

    private var songHeader: some View {
        HStack(spacing: 12) {
            ArtworkImage(data: song.artworkData, cornerRadius: 10)
                .matchedGeometryEffect(
                    id: song.id,
                    in: artworkNamespace,
                    properties: .frame
                )
                .frame(width: 68, height: 68)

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
                isShowingDetails: false,
                onToggleDetails: { onShowDetails?() }
            )
        }
    }

    @ViewBuilder
    private var lyricsContent: some View {
        if lyrics.isEmpty, let untimedText = normalizedUntimedText {
            ScrollView {
                Text(verbatim: untimedText)
                    .font(.system(size: settings.lyricsFontSize, weight: .bold))
                    .foregroundStyle(Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 24)
            }
            .scrollIndicators(.hidden)
        } else {
            AppleMusicLyricsView(
                lyrics: lyrics,
                errorMessage: errorMessage,
                highlightedLyricID: highlightedLyricID
            )
        }
    }

    private var normalizedUntimedText: String? {
        guard let untimedText else { return nil }
        let value = untimedText.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
