import SwiftUI

// MeloX's synchronized timeline, with a plain two-column-safe reading layout for iOS 18.
struct LocalLyricsScreen: View {
    @Environment(PlaybackController.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("music.showTranslation") private var showTranslation = true
    @AppStorage("music.showRomanization") private var showRomanization = false
    @State private var following = true
    let importLyrics: () -> Void

    var body: some View {
        Group {
            if player.lyricsLoading {
                ProgressView("正在读取歌词…").tint(.white).frame(maxHeight: .infinity)
            } else if !player.lyrics.timed.isEmpty {
                TimelineView(.animation(minimumInterval: 0.09, paused: !player.isPlaying)) { context in
                    let time = player.clock.position(at: context.date, duration: player.duration)
                    let lines = player.lyrics.timed
                    let state = LyricPlaybackTimeline.position(at: time, in: lines)
                    timedLyrics(lines, state: state)
                }
            } else if !player.lyrics.plain.isEmpty {
                ScrollView {
                    Text(player.lyrics.plain).font(.title3.weight(.medium)).lineSpacing(8)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(12).textSelection(.enabled)
                }
                .accessibilityIdentifier("player-lyrics-plain")
            } else {
                ContentUnavailableView {
                    Label("暂无歌词", systemImage: "quote.bubble")
                } description: {
                    Text("可导入 LRC、YRC、TTML 或 TXT 歌词，也可以把同名歌词和歌曲放在同一文件夹。")
                } actions: {
                    Button("导入歌词", action: importLyrics).buttonStyle(.borderedProminent)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: player.lyrics) { _, _ in following = true }
    }

    private func timedLyrics(_ lines: [LyricLine], state: LyricPlaybackPosition) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(lines) { line in
                        let isFocused = state.highlightedLyricID == line.id
                        let active = state.activeLyricIDs.contains(line.id)
                        lyricRow(line, active: active, isFocused: isFocused).id(line.id)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 25)
            }
            .contentMargins(.vertical, 12, for: .scrollContent)
            .defaultScrollAnchor(.top)
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("player-lyrics-timed")
            .onScrollPhaseChange { _, phase in
                if phase == .interacting, !UIAccessibility.isVoiceOverRunning { following = false }
            }
            .onChange(of: state.highlightedLyricID, initial: true) { _, target in
                if following { scroll(to: target, with: proxy) }
            }
            .onChange(of: player.seekRevision) { _, _ in
                following = true
                scroll(to: state.highlightedLyricID, with: proxy)
            }
            .overlay(alignment: .bottomTrailing) {
                if !following {
                    Button {
                        following = true
                        scroll(to: state.highlightedLyricID, with: proxy)
                    } label: { Label("回到当前歌词", systemImage: "location.fill").labelStyle(.iconOnly).padding(8) }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.circle)
                    .padding(5)
                }
            }
        }
    }

    private func lyricRow(_ line: LyricLine, active: Bool, isFocused: Bool) -> some View {
        let flipped = line.agent?.alignment == .flipped
        let horizontal: HorizontalAlignment = flipped ? .trailing : .leading
        let alignment: Alignment = flipped ? .trailing : .leading
        return Button {
            following = true
            player.seek(to: line.time)
        } label: {
            VStack(alignment: horizontal, spacing: 5) {
                if active, !line.syllables.isEmpty, !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1 / 24, paused: !player.isPlaying)) { context in
                        let time = player.clock.position(at: context.date, duration: player.duration)
                        Text(styled(line, at: time))
                    }
                    .shadow(color: .white.opacity(0.24), radius: 7)
                } else {
                    Text(line.text).foregroundStyle(.white.opacity(active ? 1 : 0.56))
                }
                if showRomanization, let romanization = line.romanization {
                    Text(romanization).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(active ? 0.83 : 0.53))
                }
                if showTranslation, let translation = line.translation {
                    Text(translation).font(.subheadline).foregroundStyle(.white.opacity(active ? 0.83 : 0.53))
                }
                if let backing = line.backgroundVocal {
                    Text(backing.text).font(.subheadline).foregroundStyle(.white.opacity(active ? 0.84 : 0.53))
                }
            }
            .font(.system(.title2, design: .default).weight(.bold))
            .multilineTextAlignment(flipped ? .trailing : .leading)
            .frame(maxWidth: .infinity, alignment: alignment)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isFocused ? [.isSelected] : [])
        .accessibilityIdentifier("lyric-\(line.text)")
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: active)
    }

    private func styled(_ line: LyricLine, at time: TimeInterval) -> AttributedString {
        var result = AttributedString()
        for word in line.syllables {
            let progress = max(0, min(1, (time - word.startTime) / max(word.endTime - word.startTime, 0.03)))
            var part = AttributedString(word.text)
            part.foregroundColor = .white.opacity(0.52 + progress * 0.48)
            result += part
        }
        return result
    }

    private func scroll(to target: String?, with proxy: ScrollViewProxy) {
        guard !UIAccessibility.isVoiceOverRunning, let target else { return }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.43, bounce: 0.10)) { proxy.scrollTo(target, anchor: .center) }
    }
}
