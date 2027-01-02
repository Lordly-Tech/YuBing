import SwiftUI

struct WatchLyricsPage: View {
    @EnvironmentObject private var coordinator: WatchPlaybackCoordinator
    @EnvironmentObject private var lyricsStore: WatchLyricsStore

    @Environment(\.isLuminanceReduced) private var isDimmed
    @AppStorage(WatchPreferenceKey.lyricsAlwaysOn) private var lyricsAlwaysOn = false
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

    let isActive: Bool

    var body: some View {
        Group {
            if !isActive || (isDimmed && !lyricsAlwaysOn) {
                Color.clear
            } else if lyricsStore.isLoading {
                ProgressView("ui.watch.lyrics.loading")
            } else if lyricsStore.lyrics.isEmpty {
                ContentUnavailableView(
                    "ui.watch.lyrics.empty.title",
                    systemImage: "quote.bubble",
                    description: Text(
                        lyricsStore.errorMessage
                            ?? L10n.string(
                                "ui.watch.lyrics.empty.description"
                            )
                    )
                )
            } else if isDimmed {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let elapsed = coordinator.isPlaying ? max(0, context.date.timeIntervalSinceNow) : 0
                    let time = coordinator.position(at: context.date) + elapsed + advanceTime
                    if let line = lyricsStore.lyrics.last(where: { $0.time <= time }) ?? lyricsStore.lyrics.first {
                        VStack(spacing: 5) {
                            Text(verbatim: line.text).font(.headline)
                            if showsTranslation, let translation = line.translation, !translation.isEmpty {
                                Text(verbatim: translation).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 20)
                    }
                }
            } else {
                activeLyrics
            }
        }
        .task(id: loadRequest) {
            guard loadRequest.isActive else { return }
            await lyricsStore.load(songID: loadRequest.songID)
        }
        .background(.clear)
        .clipped()
        .ignoresSafeArea(.container, edges: .vertical)
    }

    private var activeLyrics: some View {
        TimelineView(
            .animation(
                minimumInterval: refreshRate.minimumInterval,
                paused: !coordinator.isPlaying
            )
        ) { context in
            WatchLyricsView(
                lyrics: lyricsStore.lyrics,
                progress:
                    coordinator.position(at: context.date)
                    + lyricsPreferences.advanceTime,
                preferences: lyricsPreferences
            ) { line in
                coordinator.seek(to: line.time)
            }
        }
    }

    private var loadRequest: WatchLyricsLoadRequest {
        WatchLyricsLoadRequest(
            songID: coordinator.song?.id,
            revision: coordinator.library.lyricRevision,
            isActive: isActive
        )
    }

    private var lyricsPreferences: YuBingWatchLyricsPreferences {
        var preferences = YuBingWatchLyricsPreferences.standard
        preferences.showsTranslation = showsTranslation
        preferences.showsRomanization = showsRomanization
        preferences.advanceTime = advanceTime
        preferences.blurIntensity = blurIntensity
        preferences.distanceBlurScale = distanceBlurScale
        preferences.currentLineScale = currentLineScale
        preferences.dimAmount = dimAmount
        preferences.focusPosition = focusPosition
        preferences.usesUniformDimmingWhileBrowsing =
            usesUniformBrowsingDimming
        preferences.romanizationFontScale = romanizationFontScale
        preferences.romanizationOpacity = romanizationOpacity
        return preferences
    }

    private var refreshRate: WatchLyricsRefreshRate {
        WatchLyricsRefreshRate(rawValue: refreshRateRawValue) ?? .smooth
    }
}

private struct WatchLyricsLoadRequest: Hashable {
    let songID: Int64?
    let revision: Int
    let isActive: Bool
}
