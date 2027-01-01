import SwiftUI

struct WatchRootView: View {
    @EnvironmentObject private var connectivity: WatchConnectivityStore
    @State private var page = 0
    private var state: WatchMusicSnapshot { connectivity.snapshot }

    var body: some View {
        TabView(selection: $page) {
            tracks(queue: false).tag(0)
            playerPage.tag(1)
            lyricsPage.tag(2)
            tracks(queue: true).tag(3)
        }
        .tabViewStyle(.page)
        .alert("鱼饼", isPresented: Binding(get: { connectivity.message != nil }, set: { if !$0 { connectivity.message = nil } })) {
            Button("好") { connectivity.message = nil }
        } message: { Text(connectivity.message ?? "") }
    }

    private func tracks(queue: Bool) -> some View {
        let items = queue ? state.queue : connectivity.libraryTracks
        return NavigationStack {
            List {
                if !queue && (!connectivity.onWatch || connectivity.hasPhoneLibrary) {
                    Button { connectivity.changeSource() } label: {
                        Label(connectivity.onWatch ? "控制 iPhone" : "在手表上听", systemImage: connectivity.onWatch ? "iphone" : "applewatch")
                            .font(.callout).foregroundStyle(Color.accentColor)
                    }
                    .accessibilityIdentifier("watch-source")
                }
                if !queue && connectivity.canSync {
                    Button { connectivity.send(.init(action: .syncOffline)) } label: {
                        Label("同步到手表", systemImage: "arrow.down.to.line").font(.callout)
                    }
                }
                if items.isEmpty {
                    Text(queue ? "队列为空" : "请从 iPhone 传入歌曲")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(Array(items.enumerated()), id: \.offset) { _, track in
                    Button {
                        connectivity.send(.init(action: queue ? .playFromQueue : .play, trackID: track.id))
                        if connectivity.onWatch || connectivity.isPhoneReachable { withAnimation { page = 1 } }
                    } label: {
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title).font(.system(.body, design: .rounded).weight(.semibold)).lineLimit(1)
                                Text(track.artist.isEmpty ? "未知艺术家" : track.artist)
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            if state.currentTrackID == track.id {
                                Image(systemName: state.isPlaying ? "waveform" : "pause.fill").foregroundStyle(Color.accentColor)
                            } else if !queue && connectivity.offlineTracks[track.id] != nil {
                                Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(Color.accentColor)
                                    .accessibilityLabel("已下载到手表")
                            }
                        }
                    }
                    .accessibilityIdentifier("watch-song-\(track.id)")
                }
            }
            .listStyle(.carousel)
            .navigationTitle(queue ? "播放队列" : connectivity.onWatch ? "手表音乐" : "iPhone")
        }
    }

    private var playerPage: some View {
        VStack(spacing: 4) {
            Label(connectivity.onWatch ? "Apple Watch" : "iPhone", systemImage: connectivity.onWatch ? "applewatch" : "iphone")
                .foregroundStyle(Color.accentColor).font(.caption2.weight(.semibold))
            Text(state.currentTitle.isEmpty ? "未在播放" : state.currentTitle)
                .font(.system(.headline, design: .rounded).weight(.bold))
                .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
            Text(state.currentArtist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            if state.duration > 0 {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let time = state.position(at: context.date)
                    VStack(spacing: 0) {
                        GeometryReader { geo in
                            let width = max(1, geo.size.width)
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.22))
                                Capsule().fill(Color.accentColor).frame(width: width * time / state.duration)
                            }
                            .frame(height: 5).frame(height: geo.size.height)
                            .contentShape(Rectangle())
                            .onTapGesture { point in seek(point.x / width * state.duration) }
                        }.frame(height: 22)
                        HStack {
                            Text(timestamp(time))
                            Spacer()
                            Text(timestamp(state.duration))
                        }.font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("播放进度")
                    .accessibilityValue(timestamp(time))
                    .accessibilityIdentifier("watch-time")
                    .accessibilityAdjustableAction { direction in seek(time + (direction == .increment ? 10 : -10)) }
                }
            }
            HStack(spacing: 0) {
                Button { connectivity.send(.init(action: .previous)) } label: {
                    Image(systemName: "backward.end.fill").frame(width: 44, height: 44)
                }.accessibilityLabel("上一首").disabled(connectivity.onWatch && !connectivity.canAdvance(by: -1))
                Button { connectivity.send(.init(action: .toggle)) } label: {
                    Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3.weight(.bold)).frame(width: 46, height: 46)
                        .foregroundStyle(.black).background(Color.accentColor, in: Circle())
                }.accessibilityLabel(state.isPlaying ? "暂停" : "播放").disabled(state.currentTrackID == nil && state.queue.isEmpty)
                Button { connectivity.send(.init(action: .next)) } label: {
                    Image(systemName: "forward.end.fill").frame(width: 44, height: 44)
                }.accessibilityLabel("下一首").disabled(connectivity.onWatch && !connectivity.canAdvance(by: 1))
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
    }

    private func timestamp(_ time: Double) -> String {
        let seconds = Int(max(0, time))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func seek(_ time: Double) {
        connectivity.send(.init(action: .seek, position: min(max(time, 0), state.duration)))
    }

    private var lyricsPage: some View {
        TimelineView(.animation(minimumInterval: 0.3, paused: !state.isPlaying)) { context in
            let position = state.position(at: context.date)
            let lyrics = state.lyrics
            let activeID = lyrics.last(where: { $0.time <= position })?.id
            if lyrics.isEmpty {
                ContentUnavailableView("没有同步歌词", systemImage: "quote.bubble")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(lyrics) { line in
                                VStack(spacing: 3) {
                                    Text(line.text)
                                        .font(.system(
                                            size: line.id == activeID ? 17 : 13,
                                            weight: line.id == activeID ? .bold : .medium,
                                            design: .rounded
                                        ))
                                        .foregroundStyle(line.id == activeID ? .white : .white.opacity(0.46))
                                    if let translation = line.translation, !translation.isEmpty {
                                        Text(translation)
                                            .font(.system(size: line.id == activeID ? 12 : 10, weight: .medium))
                                            .foregroundStyle(.white.opacity(line.id == activeID ? 0.78 : 0.32))
                                    }
                                }
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                                .onTapGesture { connectivity.send(.init(action: .seek, position: line.time)) }
                                .id(line.id)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 70)
                    }
                    .onChange(of: activeID, initial: true) { old, id in
                        guard let id else { return }
                        withAnimation(old == nil ? nil : .easeInOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) }
                    }
                }
            }
        }
        .id(connectivity.snapshot.currentTrackID)
    }

}
