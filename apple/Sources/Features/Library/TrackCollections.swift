import SwiftUI

struct CollectionPlayControls: View {
    @Environment(PlaybackController.self) private var player
    let songs: [LocalTrack]

    var body: some View {
        HStack(spacing: 12) {
            Button {
                if let first = songs.first { player.play(first, within: songs, shuffled: false) }
            } label: { Label("播放", systemImage: "play.fill").frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("collection-play")
            Button {
                if let first = songs.randomElement() { player.play(first, within: songs, shuffled: true) }
            } label: { Label("随机播放", systemImage: "shuffle").frame(maxWidth: .infinity) }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .disabled(songs.isEmpty)
    }
}

struct TrackRows: View {
    @Environment(PlaybackController.self) private var player
    @Environment(LibraryStore.self) private var library
    let songs: [LocalTrack]
    var removing: ((LocalTrack) -> Void)? = nil
    @State private var newPlaylistTrack: LocalTrack?
    @State private var newPlaylistName = ""

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(songs) { track in
                HStack(spacing: 4) {
                    Button { player.play(track, within: songs) } label: { trackLabel(track) }
                        .buttonStyle(.plain).accessibilityIdentifier("track-\(track.title)")
                    Menu {
                        TrackActions(track: track) { newPlaylistName = ""; newPlaylistTrack = track }
                        if let removing { Button("从歌单移除", systemImage: "minus.circle", role: .destructive) { removing(track) } }
                    } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.rect) }
                    .accessibilityLabel("歌曲选项")
                }
                if track.id != songs.last?.id { Divider().padding(.leading, 56) }
            }
        }
        .padding(.horizontal, 10).background(.background, in: .rect(cornerRadius: 13))
        .alert("新建歌单", isPresented: Binding(get: { newPlaylistTrack != nil }, set: { if !$0 { newPlaylistTrack = nil } }), presenting: newPlaylistTrack) { track in
            TextField("歌单名称", text: $newPlaylistName)
            Button("取消", role: .cancel) {}
            Button("创建") { _ = library.newPlaylist(newPlaylistName, including: track) }
                .disabled(newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func trackLabel(_ track: LocalTrack) -> some View {
        HStack(spacing: 10) {
            ZStack {
                ArtworkView(track: track, radius: 6).frame(width: 42, height: 42)
                if player.track?.id == track.id {
                    RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.48))
                    Image(systemName: player.isPlaying ? "waveform" : "pause.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                }
            }.frame(width: 42, height: 42).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(track.artistTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if track.duration > 0 { Text(track.duration.playerTime).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 7)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct TrackActions: View {
    @Environment(PlaybackController.self) private var player
    @Environment(LibraryStore.self) private var library
    let track: LocalTrack
    let create: () -> Void

    var body: some View {
        Button {
            library.toggleFavorite(track)
        } label: {
            if library.isFavorite(track) { Label("取消收藏", systemImage: "heart.slash") }
            else { Label("收藏歌曲", systemImage: "heart") }
        }
        Button("下一首播放", systemImage: "text.line.first.and.arrowtriangle.forward") { player.enqueue(track, next: true) }
        Button("添加到队列", systemImage: "text.append") { player.enqueue(track, next: false) }
        Menu {
            Button("新建歌单", systemImage: "plus", action: create)
            ForEach(library.playlists) { list in
                Button {
                    library.add(track, to: list)
                } label: {
                    Label(list.name, systemImage: list.trackPaths.contains(track.id) ? "checkmark" : "music.note.list")
                }
                .disabled(list.trackPaths.contains(track.id))
            }
        } label: { Label("添加到歌单", systemImage: "music.note.list") }
    }
}

struct TrackCollection: View {
    let title: String
    var subtitle: String = ""
    let tracks: [LocalTrack]
    let icon: String
    var remove: ((LocalTrack) -> Void)? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if tracks.isEmpty {
                    ContentUnavailableView("暂无歌曲", systemImage: icon, description: Text("这里还没有歌曲。"))
                } else {
                    if !subtitle.isEmpty { Text(subtitle).font(.headline).foregroundStyle(.secondary) }
                    Text("\(tracks.count) 首").font(.subheadline).foregroundStyle(.secondary)
                    CollectionPlayControls(songs: tracks)
                    TrackRows(songs: tracks, removing: remove)
                }
            }.padding(18).frame(maxWidth: 960).frame(maxWidth: .infinity, alignment: .top)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(title)
    }
}

struct PlaylistDetail: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var editName = false
    @State private var deleteConfirm = false
    @State private var name = ""
    let id: UUID

    var body: some View {
        if let playlist = library.playlist(id) {
            TrackCollection(title: playlist.name, tracks: library.songs(in: playlist), icon: "music.note.list") { library.remove($0, from: playlist) }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("重命名", systemImage: "pencil") { name = playlist.name; editName = true }
                            Button("删除歌单", systemImage: "trash", role: .destructive) { deleteConfirm = true }
                        } label: { Label("歌单选项", systemImage: "ellipsis.circle") }
                    }
                }
                .alert("重命名歌单", isPresented: $editName) {
                    TextField("歌单名称", text: $name)
                    Button("取消", role: .cancel) {}
                    Button("保存") { library.renamePlaylist(id, to: name) }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .confirmationDialog("删除这个歌单？", isPresented: $deleteConfirm, titleVisibility: .visible) {
                    Button("删除歌单", role: .destructive) { library.deletePlaylist(id); dismiss() }
                } message: { Text("歌曲文件会留在资料库里。") }
        } else { ContentUnavailableView("歌单不可用", systemImage: "music.note.list") }
    }
}

struct PlayerSettings: View {
    @Environment(PlaybackController.self) private var player
    @AppStorage("music.animateBackground") private var animatedBackground = true
    @AppStorage("music.showTranslation") private var translation = true
    @AppStorage("music.showRomanization") private var romanization = false

    var body: some View {
        List {
            Section("播放与歌词") {
                Toggle("动态封面背景", isOn: $animatedBackground)
                Toggle("显示歌词翻译", isOn: $translation)
                Toggle("显示歌词音译", isOn: $romanization)
                Menu {
                    ForEach([15, 30, 45, 60], id: \.self) { value in
                        Button("\(value) 分钟") { player.setSleepTimer(minutes: value) }
                    }
                    Button("关闭定时") { player.setSleepTimer(minutes: nil) }
                } label: {
                    HStack {
                        Label("睡眠定时", systemImage: "timer")
                        Spacer()
                        if let end = player.sleepUntil { Text(end, style: .timer).monospacedDigit() }
                        else { Text("关闭") }
                    }
                }
            }
            Section("本地文件") {
                Label("MP3 · M4A · AAC · FLAC · WAV · AIFF · CAF", systemImage: "music.note")
                Text("也可把文件放到“文件 → 我的 iPhone / iPad → 鱼饼 → YuBing Library”，然后刷新资料库。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("关于") {
                LabeledContent("版本", value: version)
                Label("纯本地播放，不收集资料库内容", systemImage: "lock.shield")
                Link(destination: sourceURL) { Label("鱼饼源代码", systemImage: "chevron.left.forwardslash.chevron.right") }
                Link(destination: URL(string: "https://github.com/youshen2/MeloX")!) { Label("MeloX 上游项目", systemImage: "arrow.up.right.square") }
                NavigationLink { LicenseScreen() } label: { Label("开源许可证", systemImage: "doc.text") }
            }
        }
        .navigationTitle("设置")
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return (info?["CFBundleShortVersionString"] as? String ?? "") + " (" + (info?["CFBundleVersion"] as? String ?? "") + ")"
    }

    private var sourceURL: URL {
        let revision = Bundle.main.infoDictionary?["YuBingSourceRevision"] as? String ?? ""
        let root = "https://github.com/Lordly-Tech/YuBing"
        return URL(string: revision.count == 40 && revision.allSatisfy(\.isHexDigit) ? root + "/tree/" + revision : root)!
    }
}

private struct LicenseScreen: View {
    @State private var license = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("鱼饼使用 GNU GPL v3 发布，其中部分播放器和歌词组件来自 MeloX。")
                Text(license).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            }.frame(maxWidth: 780, alignment: .leading).padding(22).frame(maxWidth: .infinity)
        }
        .navigationTitle("开源许可证")
        .task {
            if let url = Bundle.main.url(forResource: "GPL-3.0", withExtension: "txt") {
                license = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            }
        }
    }
}
