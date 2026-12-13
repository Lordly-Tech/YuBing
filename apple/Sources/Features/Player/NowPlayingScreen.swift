import AVKit
import SwiftUI

// Portrait and split layouts are adapted from the MeloX NowPlaying and Tablet player.
struct NowPlayingScreen: View {
    @Environment(PlaybackController.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("music.animateBackground") private var animatedBackground = true
    @State private var tones = PlayerTones.fallback
    @State private var page: Page = .artwork
    @State private var showDetails = false
    @State private var showLyricsImporter = false
    @State private var lyricsTarget: LocalTrack?
    @State private var createPlaylist = false
    @State private var playlistName = ""

    private enum Page: String, CaseIterable, Identifiable {
        case artwork, lyrics, queue
        var id: Self { self }
        var icon: String { switch self { case .artwork: "square.stack"; case .lyrics: "quote.bubble"; case .queue: "list.bullet" } }
        var title: LocalizedStringKey { switch self { case .artwork: "封面"; case .lyrics: "歌词"; case .queue: "播放队列" } }
    }

    var body: some View {
        GeometryReader { proxy in
            if let track = player.track {
                let wide = proxy.size.width > 610 && proxy.size.width > proxy.size.height
                let compact = proxy.size.height < 510
                ZStack {
                    PlayerBackdrop(field: FlowingLightMotionField(songID: track.id.hashValue), tones: tones,
                                   animated: animatedBackground && player.isPlaying)
                    if wide { landscape(track: track, size: proxy.size, compact: compact) }
                    else { portrait(track: track, size: proxy.size, compact: compact) }
                }
                .transition(.opacity)
            } else {
                Color.black.ignoresSafeArea()
                Button("关闭播放器", action: { dismiss() })
            }
        }
        .preferredColorScheme(.dark)
        .foregroundStyle(.white)
        .tint(YuBingPalette.playerAccent)
        .persistentSystemOverlays(.visible)
        .sheet(isPresented: $showDetails) {
            if let track = player.track { SongDetails(track: track) }
        }
        .fileImporter(isPresented: $showLyricsImporter, allowedContentTypes: [.item]) { result in
            defer { lyricsTarget = nil }
            switch result {
            case .success(let url):
                if let track = lyricsTarget { Task { await player.attachLyrics(url, to: track) } }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError { player.failure = error.localizedDescription }
            }
        }
        .alert("播放或歌词错误", isPresented: Binding(get: { player.failure != nil }, set: { if !$0 { player.failure = nil } })) {
            Button("好", role: .cancel) { player.failure = nil }
        } message: { Text(player.failure ?? "") }
        .alert("新建歌单", isPresented: $createPlaylist) {
            TextField("歌单名称", text: $playlistName)
            Button("取消", role: .cancel) {}
            Button("创建") { _ = library.newPlaylist(playlistName, including: player.track) }
                .disabled(playlistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .onChange(of: player.track?.id) { _, _ in tones = .fallback }
    }

    private func portrait(track: LocalTrack, size: CGSize, compact: Bool) -> some View {
        VStack(spacing: compact ? 7 : 13) {
            header(track)
            ZStack {
                // Keep the hidden artwork alive so that lyric and queue pages share the cover colors.
                if page != .artwork {
                    ArtworkView(track: track, onImage: setTones).frame(width: 1, height: 1).opacity(0).allowsHitTesting(false)
                }
                switch page {
                case .artwork: hero(track, limit: min(size.width - 60, 560))
                case .lyrics: LocalLyricsScreen(importLyrics: { chooseLyrics(track) })
                case .queue: PlayerQueue()
                }
            }
            .frame(maxWidth: 680, maxHeight: .infinity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: page)
            VStack(spacing: compact ? 5 : 9) {
                trackHeader(track)
                TransportControls(compact: compact)
                pageSelector
            }
            .frame(maxWidth: 550)
        }
        .padding(.horizontal, compact ? 16 : 24)
        .padding(.top, 3)
        .padding(.bottom, compact ? 0 : 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func landscape(track: LocalTrack, size: CGSize, compact: Bool) -> some View {
        VStack(spacing: 3) {
            header(track)
            HStack(spacing: compact ? 23 : 40) {
                VStack(spacing: compact ? 4 : 13) {
                    hero(track, limit: min(size.width * 0.32, 450))
                    trackHeader(track)
                    TransportControls(compact: compact)
                }
                .frame(width: min(size.width * 0.39, 440))
                VStack(spacing: compact ? 4 : 12) {
                    pageSelector
                    Group {
                        switch page {
                        case .artwork: overview(track)
                        case .lyrics: LocalLyricsScreen(importLyrics: { chooseLyrics(track) })
                        case .queue: PlayerQueue()
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: 1100, maxHeight: .infinity)
        }
        .padding(.horizontal, compact ? 16 : 30)
        .padding(.bottom, compact ? 0 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func header(_ track: LocalTrack) -> some View {
        ZStack {
            VStack(spacing: 2) {
                Capsule().fill(.white.opacity(0.35)).frame(width: 33, height: 4).accessibilityHidden(true)
                Text("正在播放").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.72))
            }
            HStack {
                Button { dismiss() } label: { Image(systemName: "chevron.down").font(.body.weight(.semibold)).frame(width: 44, height: 44) }
                    .buttonStyle(.plain).accessibilityLabel("收起播放器").accessibilityIdentifier("player-close")
                Spacer()
                Menu {
                    Button("歌曲详情", systemImage: "info.circle") { showDetails = true }
                    Button("导入歌词", systemImage: "doc.badge.plus") { chooseLyrics(track) }
                    TrackActions(track: track) { playlistName = ""; createPlaylist = true }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
                }.accessibilityLabel("歌曲选项")
            }
        }
        .frame(maxWidth: 1100)
    }

    private func hero(_ track: LocalTrack, limit: CGFloat) -> some View {
        GeometryReader { proxy in
            let side = max(0, min(limit, proxy.size.width, proxy.size.height) - 6)
            Button { showDetails = true } label: {
                ArtworkView(track: track, radius: 13, onImage: setTones)
                    .frame(width: side, height: side)
                    .scaleEffect(player.isPlaying || reduceMotion ? 1 : 0.94)
                    .shadow(color: .black.opacity(player.isPlaying ? 0.42 : 0.26), radius: player.isPlaying ? 25 : 14, y: 12)
                    .animation(reduceMotion ? nil : .spring(response: 0.37, dampingFraction: 0.75), value: player.isPlaying)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看歌曲详情")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func trackHeader(_ track: LocalTrack) -> some View {
        HStack(spacing: 8) {
            Button { showDetails = true } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title).font(.title2.weight(.bold)).lineLimit(1).accessibilityIdentifier("player-title")
                    Text(track.artistTitle).font(.subheadline).foregroundStyle(.white.opacity(0.68)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button {
                library.toggleFavorite(track)
            } label: {
                Image(systemName: library.isFavorite(track) ? "heart.fill" : "heart")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(library.isFavorite(track) ? YuBingPalette.playerAccent : .white)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("player-favorite")
            .accessibilityLabel(library.isFavorite(track) ? Text("取消收藏") : Text("收藏歌曲"))
        }
    }

    private var pageSelector: some View {
        HStack(spacing: 13) {
            ForEach(Page.allCases) { option in
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.26)) { page = option }
                } label: {
                    Image(systemName: option.icon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white.opacity(page == option ? 1 : 0.68))
                        .frame(width: 48, height: 39)
                        .background(page == option ? .white.opacity(0.17) : .clear, in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(page == option ? [.isSelected] : [])
                .accessibilityIdentifier("player-page-\(option.rawValue)")
            }
            AirPlayPicker().frame(width: 36, height: 36).accessibilityLabel("音频输出")
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func overview(_ track: LocalTrack) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(track.albumTitle).font(.title.weight(.bold)).lineLimit(2)
            Text(track.artistTitle).font(.title3).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            Label(track.fileFormat, systemImage: "waveform").font(.footnote.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 6).background(.white.opacity(0.11), in: .capsule)
            Button("查看歌曲详情", systemImage: "info.circle") { showDetails = true }.buttonStyle(.bordered)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func setTones(_ image: UIImage?) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.42)) { tones = PlayerTones.from(image) }
    }

    private func chooseLyrics(_ track: LocalTrack) { lyricsTarget = track; showLyricsImporter = true }
}

private struct AirPlayPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor.white.withAlphaComponent(0.70)
        view.activeTintColor = UIColor(red: 1, green: 0.66, blue: 0.70, alpha: 1)
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

private struct SongDetails: View {
    @Environment(\.dismiss) private var dismiss
    let track: LocalTrack
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ArtworkView(track: track, radius: 14).frame(width: 126, height: 126)
                        .frame(maxWidth: .infinity).listRowBackground(Color.clear)
                }
                Section {
                    LabeledContent("歌曲名", value: track.title)
                    LabeledContent("艺人", value: track.artistTitle)
                    LabeledContent("专辑", value: track.albumTitle)
                    LabeledContent("格式", value: track.fileFormat)
                    if track.duration > 0 { LabeledContent("时长", value: track.duration.playerTime) }
                    if let position = track.trackNumber { LabeledContent("音轨", value: String(position)) }
                    if let disc = track.discNumber { LabeledContent("碟片", value: String(disc)) }
                }
                Section("本地文件") { Text(track.id).font(.footnote).textSelection(.enabled) }
            }
            .navigationTitle("歌曲详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
