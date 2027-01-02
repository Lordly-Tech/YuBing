import AVKit
import MediaPlayer
import SwiftUI

struct NowPlayingProgressControl: View {
    @State private var scrub = PlaybackScrub()
    @Environment(PlayerStore.self) private var player

    let song: Song
    var onShelf = false

    var body: some View {
        if onShelf {
            HStack(spacing: 10) {
                Text(formatTime(scrub.position(for: player)))
                progressSlider
                Text("−\(formatTime(max(progressMaximum - scrub.position(for: player), 0)))")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.72))
            .lineLimit(1)
            .frame(height: 44)
        } else {
            playbackProgress
        }
    }

    private var progressSlider: some View {
        Slider(
            value: scrub.binding(for: player, maximum: progressMaximum),
            in: 0...progressMaximum,
            onEditingChanged: { scrub.editing($0, player: player) }
        )
        .musicSliderHidesThumb()
        .tint(onShelf ? Color.accentColor : .white)
        .accessibilityLabel("ui.player.progress")
        .accessibilityValue(
            L10n.format(
                "ui.player.progress_accessibility",
                formatTime(scrub.position(for: player)),
                formatTime(progressMaximum)
            )
        )
        .accessibilityIdentifier(onShelf ? "home-progress" : "player-progress")
        .onDisappear { scrub.cancel() }
    }

    private var playbackProgress: some View {
        VStack(spacing: 0) {
            progressSlider

            HStack {
                Text(formatTime(scrub.position(for: player)))
                Spacer(minLength: 8)
                if player.isAutoMixTransitioning {
                    NowPlayingAutoMixStatus()
                        .animation(.smooth(duration: 0.25), value: player.isAutoMixTransitioning)
                }
                Spacer(minLength: 8)
                Text("−\(formatTime(max(player.duration - scrub.position(for: player), 0)))")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.5))
            if !player.isAutoMixTransitioning {
                NowPlayingFormatBadge()
                    .font(.system(size: 10))
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .frame(height: NowPlayingBottomControls.progressHeight)
    }

    private var progressMaximum: TimeInterval {
        max(player.duration, TimeInterval(song.durationMS) / 1_000, 1)
    }

    private func formatTime(_ value: TimeInterval) -> String {
        guard value.isFinite else { return "0:00" }
        let seconds = max(0, Int(value))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

private struct NowPlayingAutoMixStatus: View {
    @Environment(\.accessibilityReduceMotion)
    private var accessibilityReduceMotion
    @Environment(PlayerStore.self) private var player

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "waveform")
                .font(.system(size: 9, weight: .semibold))
                .symbolEffect(
                    .variableColor.iterative,
                    options: .repeating.speed(1.2),
                    isActive:
                        !accessibilityReduceMotion
                            && player.isAutoMixTransitioning
                )

            Text("ui.player.mixing")
                .fontWeight(.medium)

            ProgressView(
                value:
                    player.autoMixTransitionProgress
                        ?? 0
            )
            .progressViewStyle(.linear)
            .tint(.white)
            .frame(width: 30)

            Text(L10n.percentagePoints(Double(progressPercent)))
                .monospacedDigit()
                .frame(minWidth: 24, alignment: .trailing)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            .white.opacity(0.16),
            in: .rect(cornerRadius: 7)
        )
        .foregroundStyle(.white.opacity(0.86))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ui.player.automix_active")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        if let songName =
            player.autoMixIncomingSongName {
            return L10n.format(
                "ui.player.transitioning_to",
                songName,
                progressPercent
            )
        }
        return L10n.percentagePoints(Double(progressPercent))
    }

    private var progressPercent: Int {
        Int(
            (
                player.autoMixTransitionProgress
                    ?? 0
            ) * 100
        )
    }
}

private struct NowPlayingFormatBadge: View {
    @Environment(PlayerStore.self) private var player

    @Environment(LibraryStore.self) private var library

    var body: some View {
        if let format = player.currentAudioFormat {
            let source = player.currentSong.flatMap { library.network.service(for: $0.id) }
            let details = TrackAudioDetails(format: format, info: player.currentAudioInfo)
            AudioFormatTags(details: details, onPlayer: true, showsSpecifications: true, service: source?.kind.title)
                .frame(height: 16)
                .accessibilityIdentifier("player-audio-format")
        }
    }
}

struct PlaybackToggleButton: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(PlayerStore.self) private var player
    let controlDiameter: CGFloat
    let iconSize: CGFloat

    var body: some View {
        Button {
            player.togglePlayback()
        } label: {
            Group {
                if player.isLoading {
                    ProgressView()
                        .controlSize(iconSize < 30 ? .regular : .large)
                        .tint(.white)
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: iconSize, weight: .medium))
                        .contentTransition(
                            accessibilityReduceMotion
                                ? .identity
                                : .symbolEffect(
                                    .replace.downUp.wholeSymbol,
                                    options: .speed(1.6)
                                )
                        )
                        .animation(
                            accessibilityReduceMotion
                                ? nil
                                : .snappy(duration: 0.2, extraBounce: 0),
                            value: player.isPlaying
                        )
                }
            }
            .frame(width: controlDiameter, height: controlDiameter)
            .contentShape(.circle)
        }
        .buttonStyle(
            NowPlayingTransportButtonStyle(
                reducesMotion: accessibilityReduceMotion,
                diameter: controlDiameter
            )
        )
        .accessibilityLabel(
            player.isPlaying
                ? L10n.string("ui.player.pause")
                : L10n.string("ui.common.play")
        )
    }
}

struct NowPlayingTransportControls: View {
    enum Presentation {
        case standard
        case tablet
    }

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(PlayerStore.self) private var player

    var presentation: Presentation = .standard

    private var isTablet: Bool { presentation == .tablet }
    private var controlDiameter: CGFloat { isTablet ? 44 : 64 }

    var body: some View {
        HStack(spacing: isTablet ? 0 : nil) {
            if isTablet {
                Button(action: player.toggleShuffle) {
                    Image(systemName: "shuffle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(player.isShuffled ? .accentColor : .white.opacity(0.58))
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    player.isShuffled
                        ? L10n.string("ui.player.shuffle_off")
                        : L10n.string("ui.player.shuffle_on")
                )
                .accessibilityAddTraits(player.isShuffled ? .isSelected : [])
            }

            Spacer(minLength: isTablet ? 0 : nil)

            Button {
                Task { await player.previous() }
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: isTablet ? 24 : 34, weight: .medium))
                    .frame(width: controlDiameter, height: controlDiameter)
                    .contentShape(.circle)
            }
            .buttonStyle(
                NowPlayingTransportButtonStyle(
                    reducesMotion: accessibilityReduceMotion,
                    diameter: controlDiameter
                )
            )
            .accessibilityLabel("ui.player.previous")

            Spacer(minLength: isTablet ? 0 : nil)

            PlaybackToggleButton(controlDiameter: controlDiameter, iconSize: isTablet ? 30 : 48)
                .accessibilityIdentifier("player-toggle")

            Spacer(minLength: isTablet ? 0 : nil)

            Button {
                Task { await player.next() }
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: isTablet ? 24 : 34, weight: .medium))
                    .frame(width: controlDiameter, height: controlDiameter)
                    .contentShape(.circle)
            }
            .buttonStyle(
                NowPlayingTransportButtonStyle(
                    reducesMotion: accessibilityReduceMotion,
                    diameter: controlDiameter
                )
            )
            .accessibilityLabel("ui.player.next")

            Spacer(minLength: isTablet ? 0 : nil)

            if isTablet {
                Button(action: player.cycleRepeatMode) {
                    Image(systemName: player.repeatMode.systemImage)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.58) : .accentColor)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.repeatMode.accessibilityTitle)
                .accessibilityAddTraits(player.repeatMode == .off ? [] : .isSelected)
            }
        }
        .frame(
            height: isTablet
                ? 52
                : NowPlayingBottomControls.transportHeight
        )
    }
}

struct NowPlayingVolumeControl: View {
    @Environment(PlayerStore.self) private var player
    @Environment(AppSettings.self) private var settings
    var showsRoutePicker = true

    var body: some View {
        HStack(spacing: 10) {
            if settings.playerVolumeControlMode != .hidden {
                Image(systemName: "speaker.fill").font(.caption2)
                volumeSlider
                    .accessibilityIdentifier(showsRoutePicker ? "player-volume" : "home-volume")
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .layoutPriority(1)
                Image(systemName: "speaker.wave.3.fill").font(.caption)
            }
            if showsRoutePicker && !settings.floatingLyrics.usesAirPlaySlot {
                AudioRoutePicker().frame(width: 44, height: 44)
            }
        }
        .foregroundStyle(.white.opacity(0.62))
    }

    @ViewBuilder
    private var volumeSlider: some View {
        switch settings.playerVolumeControlMode {
        case .hidden:
            EmptyView()
        case .independent:
            Slider(
                value: Binding(
                    get: { player.volume },
                    set: { player.setVolume($0) }
                ),
                in: 0...1
            )
            .tint(.white)
            .accessibilityLabel("ui.player.volume")
        case .system:
            SystemVolumeSlider()
                .accessibilityLabel("ui.player.system_volume")
        }
    }
}

struct AudioRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        picker.activeTintColor = UIColor(named: "AccentColor") ?? .systemYellow
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

private final class AlignedSystemVolumeView: MPVolumeView {
    override func volumeSliderRect(forBounds bounds: CGRect) -> CGRect {
        bounds
    }
}

private struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> AlignedSystemVolumeView {
        let volumeView = AlignedSystemVolumeView(
            frame: CGRect(x: 0, y: 0, width: 200, height: 32)
        )
        volumeView.backgroundColor = .clear
        volumeView.showsVolumeSlider = true
        volumeView.showsRouteButton = false
        volumeView.tintColor = .white
        return volumeView
    }

    func updateUIView(
        _ volumeView: AlignedSystemVolumeView,
        context: Context
    ) {
        volumeView.showsVolumeSlider = true
        volumeView.showsRouteButton = false
        volumeView.tintColor = .white
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView: AlignedSystemVolumeView,
        context: Context
    ) -> CGSize? {
        CGSize(
            width: proposal.width ?? 200,
            height: proposal.height ?? 32
        )
    }
}

struct NowPlayingPageSelector: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion)
    private var accessibilityReduceMotion
    @Environment(PlayerStore.self) private var player

    @Binding var page: NowPlayingPage

    var body: some View {
        HStack {
            pageButton(
                page: .lyrics,
                systemImage: "quote.bubble",
                accessibilityLabel: L10n.string("ui.settings.lyrics.title")
            )
            Spacer()
            if settings.floatingLyrics.showsPlayerButton {
                FloatingLyricsButton()
                Spacer()
            } else if settings.floatingLyrics.usesAirPlaySlot {
                AudioRoutePicker().frame(width: 44, height: 44)
                Spacer()
            }
            pageButton(
                page: .queue,
                systemImage: "list.bullet",
                accessibilityLabel: L10n.string("ui.player.queue"),
                badgeSystemImage: page == .queue ? nil : player.queueModeBadgeSystemImage
            )
        }
        .padding(.horizontal, 32)
        .foregroundStyle(.white.opacity(0.72))
        .frame(height: NowPlayingBottomControls.pageSelectorHeight)
    }

    private func pageButton(
        page destination: NowPlayingPage,
        systemImage: String,
        accessibilityLabel: String,
        badgeSystemImage: String? = nil
    ) -> some View {
        let isSelected = page == destination

        return Button {
            let targetPage: NowPlayingPage =
                isSelected ? .artwork : destination
            withAnimation(
                accessibilityReduceMotion
                    ? nil
                    : NowPlayingPageTransition
                        .selectionAnimation(
                            from: page,
                            to: targetPage
                        )
            ) {
                page = targetPage
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: systemImage)
                    .symbolVariant(isSelected ? .fill : .none)
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .foregroundStyle(
                        isSelected
                            ? .black.opacity(0.68)
                            : .white.opacity(0.72)
                    )
                    .background(
                        .white.opacity(isSelected ? 0.68 : 0),
                        in: .circle
                    )

                if let badgeSystemImage {
                    Image(systemName: badgeSystemImage)
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(
                            isSelected
                                ? .white.opacity(0.9)
                                : .black.opacity(0.74)
                        )
                        .frame(width: 15, height: 15)
                        .background(
                            isSelected
                                ? .black.opacity(0.58)
                                : .white.opacity(0.82),
                            in: .circle
                        )
                        .offset(x: 3, y: 1)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier("player-page-\(destination.rawValue)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension View {
    @ViewBuilder
    func musicSliderHidesThumb() -> some View {
        if #available(iOS 26.0, *) {
            sliderThumbVisibility(.hidden)
        } else {
            self
        }
    }
}
