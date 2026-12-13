import SwiftUI

struct TransportControls: View {
    @Environment(PlaybackController.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let compact: Bool
    @State private var draft: TimeInterval?
    @State private var dragging = false

    var body: some View {
        VStack(spacing: compact ? 1 : 8) {
            TimelineView(.animation(minimumInterval: 1.0 / 12, paused: !player.isPlaying || dragging)) { context in
                let duration = max(player.duration, 0)
                let time = min(draft ?? player.clock.position(at: context.date, duration: duration), duration)
                VStack(spacing: compact ? 0 : 2) {
                    Slider(value: Binding(
                        get: { time },
                        set: { value in
                            if dragging { draft = value }
                            else { player.seek(to: value) }
                        }
                    ), in: 0...max(duration, 0.1), onEditingChanged: { editing in
                        dragging = editing
                        if !editing, let draft { player.seek(to: draft); self.draft = nil }
                    })
                    .tint(.white.opacity(0.83))
                    .disabled(duration <= 0)
                    .accessibilityLabel("播放进度")
                    .accessibilityValue(time.playerTime)
                    .accessibilityIdentifier("player-progress")
                    HStack {
                        Text(time.playerTime)
                        Spacer()
                        Text("−" + max(duration - time, 0).playerTime)
                    }
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(.white.opacity(0.71))
                    .accessibilityHidden(true)
                }
            }
            HStack(spacing: 0) {
                Button { player.toggleShuffle() } label: {
                    Image(systemName: "shuffle").font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(player.isShuffled ? 1 : 0.50))
                        .frame(width: 42, height: 44)
                        .background(player.isShuffled ? .white.opacity(0.15) : .clear, in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("随机播放")
                .accessibilityAddTraits(player.isShuffled ? [.isSelected] : [])
                .accessibilityIdentifier("player-shuffle")
                Spacer(minLength: 1)
                Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: compact ? 19 : 24, weight: .semibold)) }
                    .buttonStyle(NowPlayingTransportButtonStyle(reducesMotion: reduceMotion, diameter: compact ? 44 : 54))
                    .accessibilityLabel("上一首")
                Button { player.togglePlayback() } label: {
                    Group {
                        if player.isLoading && player.wantsPlayback { ProgressView().controlSize(.regular).tint(.white) }
                        else { Image(systemName: player.wantsPlayback ? "pause.fill" : "play.fill").font(.system(size: compact ? 29 : 38, weight: .semibold)) }
                    }
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                }
                .buttonStyle(NowPlayingTransportButtonStyle(reducesMotion: reduceMotion, diameter: compact ? 54 : 68))
                .accessibilityIdentifier("player-toggle")
                .accessibilityLabel(player.wantsPlayback ? Text("暂停") : Text("播放"))
                Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: compact ? 19 : 24, weight: .semibold)) }
                    .buttonStyle(NowPlayingTransportButtonStyle(reducesMotion: reduceMotion, diameter: compact ? 44 : 54))
                    .opacity(player.canAdvance ? 1 : 0.38).disabled(!player.canAdvance)
                    .accessibilityIdentifier("player-next")
                    .accessibilityLabel("下一首")
                Spacer(minLength: 1)
                Button { player.cycleRepeat() } label: {
                    Image(systemName: player.repeatMode.systemImage).font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(player.repeatMode == .off ? 0.50 : 1))
                        .frame(width: 42, height: 44)
                        .background(player.repeatMode == .off ? .clear : .white.opacity(0.15), in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(player.repeatMode.accessibilityTitle))
                .accessibilityIdentifier("player-repeat")
            }
        }
        .onChange(of: player.track?.id) { _, _ in dragging = false; draft = nil }
    }
}
