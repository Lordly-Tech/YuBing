import SwiftUI

struct LibraryHome: View {
    @Environment(LibraryStore.self) private var library
    @State private var category: Category = .songs
    @State private var createPlaylist = false
    @State private var newName = ""
    let importFiles: () -> Void

    private enum Category: String, CaseIterable, Identifiable {
        case songs, albums, artists, playlists
        var id: Self { self }
        var title: LocalizedStringKey {
            switch self {
            case .songs: "歌曲分类"
            case .albums: "专辑分类"
            case .artists: "艺人分类"
            case .playlists: "歌单"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let notice = library.notice {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "info.circle.fill").foregroundStyle(YuBingPalette.accent)
                        Text(notice).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
                        Button { library.dismissNotice() } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).accessibilityLabel("关闭提示")
                    }
                    .padding(12)
                    .background(.regularMaterial, in: .rect(cornerRadius: 12))
                }
                if !library.ready && library.busy {
                    ProgressView("正在读取曲库…").frame(maxWidth: .infinity, minHeight: 250)
                } else if library.tracks.isEmpty, category != .playlists {
                    emptyLibrary
                } else {
                    shortcuts
                    Picker("资料库分类", selection: $category) {
                        ForEach(Category.allCases) { category in Text(category.title).tag(category) }
                    }
                    .pickerStyle(.segmented)
                    catalog
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 1080)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("library")
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("资料库")
        .refreshable { await library.refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: importFiles) { Label("导入音乐", systemImage: "square.and.arrow.down") }
                    .disabled(library.busy).accessibilityIdentifier("library-import")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("刷新曲库", systemImage: "arrow.clockwise") { Task { await library.refresh() } }
                        .disabled(library.busy)
                    Button("新建歌单", systemImage: "text.badge.plus") { newName = ""; createPlaylist = true }
                } label: { Label("曲库选项", systemImage: "ellipsis.circle") }
            }
        }
        .overlay(alignment: .bottom) {
            if library.busy && library.ready {
                ProgressView("正在整理本地文件…").font(.footnote)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(.regularMaterial, in: Capsule()).padding(8).allowsHitTesting(false)
            }
        }
        .alert("新建歌单", isPresented: $createPlaylist) {
            TextField("歌单名称", text: $newName)
            Button("取消", role: .cancel) {}
            Button("创建") { _ = library.newPlaylist(newName); category = .playlists }
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private var emptyLibrary: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "music.note.list").font(.system(size: 40, weight: .semibold)).accessibilityHidden(true)
            Text("你的音乐，随时可听").font(.largeTitle.weight(.bold))
            Text("从“文件”导入音频或文件夹，歌曲、封面和歌词都保存在这台设备上。")
                .font(.subheadline).foregroundStyle(.white.opacity(0.88)).fixedSize(horizontal: false, vertical: true)
            Button(action: importFiles) { Label("导入音乐", systemImage: "plus").font(.headline) }
                .buttonStyle(.borderedProminent).tint(.white).foregroundStyle(Color(red: 0.40, green: 0.08, blue: 0.18))
                .disabled(library.busy)
                .accessibilityIdentifier("empty-import")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(26)
        .foregroundStyle(.white)
        .background {
            RoundedRectangle(cornerRadius: 22).fill(LinearGradient(colors: [Color(red: 0.55, green: 0.12, blue: 0.25),
                Color(red: 0.26, green: 0.10, blue: 0.29)], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .padding(.top, 8)
    }

    private var shortcuts: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { shortcutCards }.fixedSize(horizontal: true, vertical: false).frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 10) { shortcutCards }
        }
    }

    @ViewBuilder private var shortcutCards: some View {
        NavigationLink {
            TrackCollection(title: String(localized: "我的收藏"), tracks: library.favorites, icon: "heart.fill")
        } label: {
            ShortCutCard(title: "我的收藏", count: library.favorites.count, symbol: "heart.fill", color: YuBingPalette.accent)
        }.buttonStyle(.plain)
        NavigationLink {
            TrackCollection(title: String(localized: "最近播放"), tracks: library.recent, icon: "clock.fill")
        } label: {
            ShortCutCard(title: "最近播放", count: library.recent.count, symbol: "clock.fill", color: .indigo)
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var catalog: some View {
        switch category {
        case .songs:
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("所有歌曲").font(.title2.weight(.bold))
                    Spacer()
                    Text("\(library.tracks.count) 首").font(.subheadline).foregroundStyle(.secondary)
                }
                CollectionPlayControls(songs: library.tracks)
                TrackRows(songs: library.tracks)
            }
        case .albums:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 14)], alignment: .leading, spacing: 18) {
                ForEach(library.albums) { group in
                    NavigationLink {
                        TrackCollection(title: group.title, subtitle: group.subtitle, tracks: group.tracks, icon: "square.stack")
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            ArtworkView(track: group.tracks.first(where: { $0.artworkKey != nil }) ?? group.tracks.first, radius: 11)
                                .aspectRatio(1, contentMode: .fit)
                            Text(group.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                            Text(group.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }.frame(maxWidth: .infinity, alignment: .topLeading)
                    }.buttonStyle(.plain)
                }
            }
        case .artists:
            LazyVStack(spacing: 1) {
                ForEach(library.artists) { group in
                    NavigationLink {
                        TrackCollection(title: group.title, tracks: group.tracks, icon: "person.crop.circle")
                    } label: {
                        LibraryGroupRow(title: group.title, count: group.tracks.count, cover: group.tracks.first(where: { $0.artworkKey != nil }), icon: "person.fill")
                    }.buttonStyle(.plain)
                    Divider().padding(.leading, 62)
                }
            }
            .padding(.horizontal, 12).background(.background, in: .rect(cornerRadius: 14))
        case .playlists:
            VStack(alignment: .leading, spacing: 10) {
                Button { newName = ""; createPlaylist = true } label: { Label("新建歌单", systemImage: "plus") }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("playlist-create")
                if library.playlists.isEmpty {
                    ContentUnavailableView("暂无歌单", systemImage: "music.note.list", description: Text("创建歌单，把喜欢的歌曲放在一起。"))
                } else {
                    LazyVStack(spacing: 1) {
                        ForEach(library.playlists) { playlist in
                            let songs = library.songs(in: playlist)
                            NavigationLink {
                                PlaylistDetail(id: playlist.id)
                            } label: {
                                LibraryGroupRow(title: playlist.name, count: songs.count, cover: songs.first(where: { $0.artworkKey != nil }), icon: "music.note.list")
                            }.buttonStyle(.plain)
                            Divider().padding(.leading, 62)
                        }
                    }
                    .padding(.horizontal, 12).background(.background, in: .rect(cornerRadius: 14))
                }
            }
        }
    }
}

private struct ShortCutCard: View {
    let title: LocalizedStringKey
    let count: Int
    let symbol: String
    let color: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color).font(.title3.weight(.semibold)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text("\(count) 首").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(minWidth: 115)
        .padding(12)
        .background(.background, in: .rect(cornerRadius: 13))
        .accessibilityElement(children: .combine)
    }
}

private struct LibraryGroupRow: View {
    let title: String
    let count: Int
    let cover: LocalTrack?
    let icon: String

    var body: some View {
        HStack(spacing: 12) {
            if let cover { ArtworkView(track: cover, radius: 6).frame(width: 42, height: 42) }
            else {
                Image(systemName: icon).font(.title3).foregroundStyle(YuBingPalette.accent)
                    .frame(width: 42, height: 42).background(YuBingPalette.accent.opacity(0.10), in: .rect(cornerRadius: 6))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium)).lineLimit(2)
                Text("\(count) 首").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct MusicSearch: View {
    @Environment(LibraryStore.self) private var library
    @State private var query = ""

    var body: some View {
        let results = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : library.tracks.filter { $0.matches(query) }
        ScrollView {
            if query.isEmpty {
                ContentUnavailableView("搜索本地音乐", systemImage: "magnifyingglass", description: Text("查找歌曲、艺人、专辑或文件名。"))
            } else if results.isEmpty {
                ContentUnavailableView("没有找到歌曲", systemImage: "magnifyingglass", description: Text("试试其他关键词。"))
            } else {
                TrackRows(songs: results).padding(16).frame(maxWidth: 960).frame(maxWidth: .infinity)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("搜索")
        .searchable(text: $query, prompt: "歌曲、艺人、专辑")
    }
}
