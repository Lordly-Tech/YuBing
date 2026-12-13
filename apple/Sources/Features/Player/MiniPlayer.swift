import SwiftUI

// Adapted from MeloX's MiniPlayerView. See THIRD_PARTY.md.
struct MiniPlayer: View {
    @Environment(PlaybackController.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let track: LocalTrack
    let open: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: open) {
                HStack(spacing: 10) {
                    ArtworkView(track: track, radius: 6).frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(track.artistTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .accessibilityIdentifier("mini-open")
            .accessibilityLabel("打开正在播放")
            .accessibilityValue(Text(track.title))
            .simultaneousGesture(DragGesture(minimumDistance: 45).onEnded { gesture in
                guard abs(gesture.translation.width) > abs(gesture.translation.height) * 2 else { return }
                if gesture.translation.width < 0 { player.next() } else { player.previous() }
            })
            .accessibilityAction(named: Text("上一首")) { player.previous() }
            .accessibilityAction(named: Text("下一首")) { player.next() }
            Button { player.togglePlayback() } label: {
                if player.isLoading && player.wantsPlayback {
                    ProgressView().controlSize(.small).frame(width: 44, height: 44)
                } else {
                    Image(systemName: player.wantsPlayback ? "pause.fill" : "play.fill")
                        .font(.title3.weight(.semibold)).frame(width: 44, height: 44)
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                }
            }
            .accessibilityIdentifier("mini-toggle")
            .accessibilityLabel(player.wantsPlayback ? Text("暂停") : Text("播放"))
            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("下一首")
            .disabled(!player.canAdvance)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.regularMaterial, in: .rect(cornerRadius: 15))
        .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(.primary.opacity(0.10), lineWidth: 0.6).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.09), radius: 12, y: 4)
        .frame(maxWidth: 720)
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity)
    }
}
