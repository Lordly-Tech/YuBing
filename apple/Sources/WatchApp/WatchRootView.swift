import SwiftUI

struct WatchRootView: View {
    @EnvironmentObject private var connectivity: WatchConnectivityStore

    var body: some View {
        TabView {
            libraryPage
            queuePage
            playerPage
            lyricsPage
        }
        .tabViewStyle(.verticalPage)
    }

    private var libraryPage: some View {
        NavigationStack {
            Group {
                if connectivity.snapshot.tracks.isEmpty {
                    ContentUnavailableView(
                        "还没有本地音乐",
                        systemImage: "music.note.list",
                        description: Text("打开 iPhone 上的鱼饼并导入歌曲。")
                    )
                } else {
                    List(connectivity.snapshot.tracks) { track in
                        Button {
                            connectivity.send(.init(action: .play, trackID: track.id))
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .lineLimit(1)
                                    .font(.system(.body, design: .rounded).weight(.semibold))
                                if !track.artist.isEmpty {
                                    Text(track.artist)
                                        .lineLimit(1)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.carousel)
                }
            }
            .navigationTitle("本地音乐")
            .safeAreaInset(edge: .bottom) { connectionStatus }
        }
    }

    private var queuePage: some View {
        NavigationStack {
            Group {
                if connectivity.snapshot.queue.isEmpty {
                    ContentUnavailableView(
                        "播放队列为空",
                        systemImage: "text.line.first.and.arrowtriangle.forward",
                        description: Text("从本地音乐列表选择歌曲开始播放。")
                    )
                } else {
                    List(connectivity.snapshot.queue) { track in
                        Button {
                            connectivity.send(.init(action: .playFromQueue, trackID: track.id))
                        } label: {
                            HStack(spacing: 8) {
                                if track.id == connectivity.snapshot.currentTrackID {
                                    Image(systemName: connectivity.snapshot.isPlaying ? "waveform" : "pause.fill")
                                        .foregroundStyle(.red)
                                        .font(.caption2)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.system(.body, design: .rounded).weight(.semibold))
                                        .lineLimit(1)
                                    Text(track.artist.isEmpty ? "未知艺术家" : track.artist)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.carousel)
                }
            }
            .navigationTitle("播放队列")
        }
    }

    private var playerPage: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.red)
            Text(connectivity.snapshot.currentTitle.isEmpty
                 ? "未在播放"
                 : connectivity.snapshot.currentTitle)
                .font(.system(.headline, design: .rounded).weight(.bold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(connectivity.snapshot.currentArtist)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if connectivity.snapshot.duration > 0 {
                Slider(
                    value: Binding(
                        get: {
                            min(connectivity.snapshot.progress, connectivity.snapshot.duration)
                        },
                        set: { connectivity.send(.init(action: .seek, position: $0)) }
                    ),
                    in: 0...connectivity.snapshot.duration
                )
                .tint(.red)
                .accessibilityLabel("播放进度")
            }
            HStack(spacing: 22) {
                Button {
                    connectivity.send(.init(action: .previous))
                } label: {
                    Image(systemName: "backward.end.fill")
                }
                .accessibilityLabel("上一首")
                Button {
                    connectivity.send(.init(action: .toggle))
                } label: {
                    Image(systemName: connectivity.snapshot.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3.weight(.bold))
                }
                .accessibilityLabel(connectivity.snapshot.isPlaying ? "暂停" : "播放")
                Button {
                    connectivity.send(.init(action: .next))
                } label: {
                    Image(systemName: "forward.end.fill")
                }
                .accessibilityLabel("下一首")
            }
            .buttonStyle(.plain)
            connectionStatus
        }
        .padding(.horizontal, 8)
        .navigationTitle("正在播放")
    }

    private var lyricsPage: some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: !connectivity.snapshot.isPlaying)) { context in
            let position = connectivity.snapshot.progress
                + (connectivity.snapshot.isPlaying
                   ? max(0, context.date.timeIntervalSince(connectivity.snapshot.updatedAt))
                   : 0)
            let activeID = connectivity.snapshot.lyrics.last(where: { $0.time <= position })?.id
            if connectivity.snapshot.lyrics.isEmpty {
                ContentUnavailableView(
                    "没有同步歌词",
                    systemImage: "quote.bubble",
                    description: Text("请先在 iPhone 上打开这首歌的歌词。")
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(connectivity.snapshot.lyrics) { line in
                                Text(line.text)
                                    .font(.system(
                                        size: line.id == activeID ? 17 : 13,
                                        weight: line.id == activeID ? .bold : .medium,
                                        design: .rounded
                                    ))
                                    .foregroundStyle(line.id == activeID ? .white : .white.opacity(0.46))
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .id(line.id)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 18)
                    }
                    .onChange(of: activeID) { _, id in
                        guard let id else { return }
                        withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .center) }
                    }
                }
            }
        }
        .navigationTitle("歌词")
    }

    private var connectionStatus: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(connectivity.isPhoneReachable ? Color.green : Color.secondary)
                .frame(width: 6, height: 6)
            Text(connectivity.isPhoneReachable ? "已连接 iPhone" : "等待 iPhone 连接")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.top, 4)
    }
}
