import Combine
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// Album and playlist presentation adapted from youshen2/MeloX (GPL-3.0).

struct MusicAlbum: Identifiable {
    let id: String
    let title: String
    let artist: String
    let year: String?
    let genre: String?
    let artworkData: Data?
    let tracks: [LibraryItem]

    var detailText: String {
        [artist, year, genre]
            .compactMap(musicCleaned)
            .joined(separator: " · ")
    }
}
private enum MusicLibraryPage: String, CaseIterable, Identifiable {
    case all, songs, albums, artists, playlists

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .all: "总览"
        case .songs: "歌曲"
        case .albums: "专辑"
        case .artists: "艺人"
        case .playlists: "歌单"
        }
    }
}

private enum LocalSongOrder: String, CaseIterable, Identifiable {
    case title, artist, recentlyModified

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .title: "名称"
        case .artist: "艺人"
        case .recentlyModified: "最近修改"
        }
    }
}

private struct LocalMusicArtist: Identifiable {
    let id: String
    let name: String
    let artworkData: Data?
    let tracks: [LibraryItem]
}

private struct LocalAlbumKey: Hashable {
    let title: String
    let artist: String

    var id: String { "\(title.utf8.count):\(title)\(artist)" }
}

struct MusicLibraryView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayerController
    @Environment(\.locale) private var locale
    @AppStorage("yubing.music.library.songOrder") private var songOrder = LocalSongOrder.title
    @State private var page: MusicLibraryPage = .all
    @State private var query = ""
    @State private var showsCreatePlaylist = false
    @State private var newPlaylistName = ""
    @State private var addToPlaylistItem: LibraryItem?
    @State private var deletingTrack: LibraryItem?
    @State private var audioTracks: [LibraryItem] = []
    @State private var catalogMetadata: [String: EmbeddedAudioMetadata] = [:]
    @State private var displayedTracks: [LibraryItem] = []
    @State private var displayedAlbums: [MusicAlbum] = []
    @State private var displayedArtists: [LocalMusicArtist] = []

    var onImport: (() -> Void)? = nil

    private let artworkColumns = [GridItem(.adaptive(minimum: 132, maximum: 250), spacing: 15, alignment: .top)]

    var body: some View {
        let playlists = page == .all || page == .playlists ? matchingPlaylists : []
        VStack(spacing: 0) {
            categoryPicker
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    switch page {
                    case .all:
                        overview(tracks: displayedTracks, albums: displayedAlbums, artists: displayedArtists, playlists: playlists)
                    case .songs:
                        songsPage(tracks: displayedTracks)
                    case .albums:
                        if displayedAlbums.isEmpty { emptyResults("暂无专辑", symbol: "square.stack") }
                        else { albumGrid(displayedAlbums) }
                    case .artists:
                        if displayedArtists.isEmpty { emptyResults("暂无艺人", symbol: "person.2") }
                        else { artistGrid(displayedArtists) }
                    case .playlists:
                        playlistPage(playlists)
                    }
                }
                .frame(maxWidth: YuBingMetrics.contentMaxWidth, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 92)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.top)
            .id(page)
        }
        .navigationTitle("本地音乐")
        .searchable(text: $query, prompt: "搜索歌曲、艺人或专辑")
        .toolbar {
            if let onImport {
                ToolbarItem(placement: .primaryAction) {
                    Button(action: onImport) { Label("添加音乐", systemImage: "plus") }
                }
            }
        }
        .onReceive(store.$items) { items in
            let visibleTracks = items.filter { $0.kind == .music && $0.url.isFileURL }
            if audioTracks != visibleTracks { audioTracks = visibleTracks }
        }
        .onReceive(player.$metadataByPath.throttle(for: .milliseconds(250), scheduler: RunLoop.main, latest: true)) {
            catalogMetadata = $0
            refreshCatalog()
        }
        .onChange(of: audioTracks, initial: true) { refreshCatalog() }
        .onChange(of: query) { refreshCatalog() }
        .onChange(of: songOrder) { refreshCatalog() }
        .task(id: audioTracks) {
            for track in audioTracks where player.metadataByPath[track.relativePath] == nil {
                guard !Task.isCancelled else { return }
                _ = await player.loadMetadata(for: track)
            }
        }
        .sheet(item: $addToPlaylistItem) { item in
            AddToLocalPlaylistSheet(item: item)
        }
        .confirmationDialog(deleteTrackDialogTitle, isPresented: deleteTrackPresented, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let deletingTrack { store.delete(deletingTrack) }
                deletingTrack = nil
            }
            Button("取消", role: .cancel) { deletingTrack = nil }
        } message: {
            Text("此操作会从本地资料库中删除歌曲文件，并自动从歌单中移除。")
        }
        .alert("新建歌单", isPresented: $showsCreatePlaylist) {
            TextField("歌单名称", text: $newPlaylistName)
            Button("取消", role: .cancel) { newPlaylistName = "" }
            Button("创建") {
                store.createMusicPlaylist(named: newPlaylistName)
                newPlaylistName = ""
            }
            .disabled(musicCleaned(newPlaylistName) == nil)
        } message: {
            Text("创建一个本地音乐歌单。")
        }
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(MusicLibraryPage.allCases) { category in
                    Button { page = category } label: {
                        Text(category.title)
                            .font(.subheadline.weight(.semibold))
                            .fixedSize()
                            .padding(.horizontal, 14)
                            .frame(minHeight: 42)
                            .foregroundStyle(page == category ? Color.white : Color.primary)
                            .background(page == category ? Color.accentColor : Color.primary.opacity(0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(page == category ? .isSelected : [])
                }
            }
            .padding(.horizontal, 18)
        }
        .scrollIndicators(.hidden)
        .padding(.vertical, 6)
        .background(.bar)
    }

    @ViewBuilder
    private func overview(
        tracks: [LibraryItem], albums: [MusicAlbum], artists: [LocalMusicArtist], playlists: [MusicPlaylist]
    ) -> some View {
        if audioTracks.isEmpty && !isSearching {
            ContentUnavailableView {
                Label("还没有音乐", systemImage: "music.note.list")
            } description: {
                Text("支持 MP3、FLAC、WAV、AAC、AIFF、M4A、DSD、DSF、APE、OGG、Opus 与 WMA。")
            } actions: {
                if let onImport {
                    Button(action: onImport) { Label("添加音乐", systemImage: "plus") }
                        .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 280)
        } else if isSearching {
            if tracks.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty {
                ContentUnavailableView.search(text: query)
            }
            if !tracks.isEmpty {
                collectionSection(.songs, count: tracks.count) { trackList(Array(tracks.prefix(8)), queue: tracks) }
            }
            if !albums.isEmpty { collectionSection(.albums, count: albums.count) { albumGrid(Array(albums.prefix(6))) } }
            if !artists.isEmpty { collectionSection(.artists, count: artists.count) { artistGrid(Array(artists.prefix(6))) } }
            if !playlists.isEmpty { collectionSection(.playlists, count: playlists.count) { playlistGrid(Array(playlists.prefix(6))) } }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text(AppLocalization.format("%@ 首歌曲 · %@ 张专辑", tracks.count.formatted(), albums.count.formatted()))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                playbackActions(tracks)
            }

            let recent = Array(store.recents.lazy.filter { $0.kind == .music && $0.url.isFileURL }.prefix(5))
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("最近打开").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    trackList(recent, queue: recent)
                }
            }
            if !playlists.isEmpty { collectionSection(.playlists, count: playlists.count) { playlistGrid(Array(playlists.prefix(6))) } }
            if !albums.isEmpty { collectionSection(.albums, count: albums.count) { albumGrid(Array(albums.prefix(6))) } }
            if !artists.isEmpty { collectionSection(.artists, count: artists.count) { artistGrid(Array(artists.prefix(6))) } }
            if !tracks.isEmpty { collectionSection(.songs, count: tracks.count) { trackList(Array(tracks.prefix(8)), queue: tracks) } }
        }
    }

    private func collectionSection<Content: View>(
        _ destination: MusicLibraryPage, count: Int, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { page = destination } label: {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(destination.title).font(.title2.bold())
                    Text(count.formatted()).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    @ViewBuilder
    private func songsPage(tracks: [LibraryItem]) -> some View {
        if tracks.isEmpty {
            emptyResults("暂无歌曲", symbol: "music.note.list")
        } else {
            HStack {
                playbackActions(tracks)
                Spacer(minLength: 0)
                Menu {
                    Picker("排序", selection: $songOrder) {
                        ForEach(LocalSongOrder.allCases) { order in Text(order.title).tag(order) }
                    }
                } label: {
                    Label("排序", systemImage: "arrow.up.arrow.down")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 40, minHeight: 40)
                }
                .menuStyle(.borderlessButton)
            }
            trackList(tracks, queue: tracks)
        }
    }

    private func playbackActions(_ tracks: [LibraryItem]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                playButton(tracks)
                shuffleButton(tracks)
            }
            VStack(alignment: .leading, spacing: 10) {
                playButton(tracks)
                shuffleButton(tracks)
            }
        }
    }

    private func playButton(_ tracks: [LibraryItem]) -> some View {
        Button {
            play(tracks.first, in: tracks, shuffled: false)
        } label: { Label("播放全部", systemImage: "play.fill") }
            .buttonStyle(.borderedProminent)
    }

    private func shuffleButton(_ tracks: [LibraryItem]) -> some View {
        Button {
            play(tracks.randomElement(), in: tracks, shuffled: true)
        } label: { Label("随机播放", systemImage: "shuffle") }
            .buttonStyle(.bordered)
    }

    private func play(_ track: LibraryItem?, in tracks: [LibraryItem], shuffled: Bool? = nil) {
        guard let track else { return }
        if let shuffled, shuffled != player.isShuffleEnabled { player.toggleShuffle() }
        if shuffled == nil, player.currentItem?.id == track.id, player.queue == tracks {
            player.togglePlayback()
        } else {
            player.play(track, in: tracks)
        }
        store.markOpened(track)
    }

    private func trackList(_ tracks: [LibraryItem], queue: [LibraryItem]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(tracks) { item in
                HStack(spacing: 6) {
                    Button { play(item, in: queue) } label: {
                        LocalTrackRow(item: item, showsArtwork: true)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { trackActions(item) }

                    Menu { trackActions(item) } label: {
                        Label("更多", systemImage: "ellipsis")
                            .labelStyle(.iconOnly)
                            .font(.body.weight(.semibold))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton)
                }
                if item.id != tracks.last?.id { Divider().padding(.leading, 62) }
            }
        }
    }

    private func trackActions(_ item: LibraryItem) -> some View {
        LocalTrackContextActions(item: item, addToPlaylistItem: $addToPlaylistItem, onDelete: { deletingTrack = item })
    }

    private func albumGrid(_ albums: [MusicAlbum]) -> some View {
        LazyVGrid(columns: artworkColumns, alignment: .leading, spacing: 18) {
            ForEach(albums) { album in
                NavigationLink {
                    LocalAlbumDetailView(album: album)
                } label: {
                    LocalCollectionCard(
                        title: album.title, subtitle: album.artist, artworkData: album.artworkData, symbol: "square.stack.fill"
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func artistGrid(_ artists: [LocalMusicArtist]) -> some View {
        LazyVGrid(columns: artworkColumns, alignment: .leading, spacing: 18) {
            ForEach(artists) { artist in
                NavigationLink {
                    LocalArtistDetailView(artist: artist)
                } label: {
                    LocalCollectionCard(
                        title: artist.name,
                        subtitle: AppLocalization.format("%@ 首歌曲", artist.tracks.count.formatted()),
                        artworkData: artist.artworkData,
                        symbol: "person.crop.circle.fill"
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func playlistPage(_ playlists: [MusicPlaylist]) -> some View {
        Button { showsCreatePlaylist = true } label: {
            Label("新建歌单", systemImage: "plus")
        }
        .buttonStyle(.bordered)
        if playlists.isEmpty { ContentUnavailableView.search(text: query) }
        else { playlistGrid(playlists) }
    }

    private func playlistGrid(_ playlists: [MusicPlaylist]) -> some View {
        LazyVGrid(columns: artworkColumns, alignment: .leading, spacing: 18) {
            ForEach(playlists) { playlist in
                NavigationLink {
                    LocalPlaylistDetailView(playlist: playlist)
                } label: {
                    LocalPlaylistCard(playlist: playlist)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func emptyResults(_ title: LocalizedStringKey, symbol: String) -> some View {
        if isSearching { ContentUnavailableView.search(text: query) }
        else { ContentUnavailableView(title, systemImage: symbol).frame(maxWidth: .infinity, minHeight: 210) }
    }

    private var isSearching: Bool { musicCleaned(query) != nil }

    private var matchingPlaylists: [MusicPlaylist] {
        store.orderedMusicPlaylists.filter { !isSearching || matches([store.displayName(for: $0)]) }
    }

    private func sortedTracks() -> [LibraryItem] {
        audioTracks.sorted { left, right in
            let leftMetadata = catalogMetadata[left.id]
            let rightMetadata = catalogMetadata[right.id]
            if songOrder == .recentlyModified, left.modifiedAt != right.modifiedAt {
                return left.modifiedAt > right.modifiedAt
            }
            if songOrder == .artist {
                let comparison = (musicCleaned(leftMetadata?.artist) ?? "").localizedStandardCompare(musicCleaned(rightMetadata?.artist) ?? "")
                if comparison != .orderedSame { return comparison == .orderedAscending }
            }
            let titleComparison = (musicCleaned(leftMetadata?.title) ?? left.displayName)
                .localizedStandardCompare(musicCleaned(rightMetadata?.title) ?? right.displayName)
            if titleComparison != .orderedSame { return titleComparison == .orderedAscending }
            return left.id.localizedStandardCompare(right.id) == .orderedAscending
        }
    }

    private func matchesTrack(_ item: LibraryItem) -> Bool {
        guard isSearching else { return true }
        let metadata = catalogMetadata[item.id]
        return matches([item.displayName, metadata?.title, metadata?.artist, metadata?.albumArtist, metadata?.album])
    }

    private func matches(_ fields: [String?]) -> Bool {
        let values = fields.compactMap(musicCleaned)
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { term in
            values.contains { $0.range(of: String(term), options: [.caseInsensitive, .diacriticInsensitive], locale: locale) != nil }
        }
    }

    private func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale)
    }

    private func albumKey(for item: LibraryItem) -> LocalAlbumKey? {
        guard let metadata = catalogMetadata[item.id], let title = musicCleaned(metadata.album) else { return nil }
        return LocalAlbumKey(title: normalized(title), artist: normalized(albumArtist(for: metadata)))
    }

    private func albumArtist(for metadata: EmbeddedAudioMetadata) -> String {
        musicCleaned(metadata.albumArtist) ?? musicCleaned(metadata.artist) ?? AppLocalization.string("未知艺人")
    }

    private func refreshCatalog() {
        let sorted = sortedTracks()
        displayedTracks = sorted.filter(matchesTrack)
        displayedAlbums = albums(from: sorted)
        displayedArtists = artists(from: sorted)
    }

    private func albums(from tracks: [LibraryItem]) -> [MusicAlbum] {
        var groups: [LocalAlbumKey: [LibraryItem]] = [:]
        for track in tracks {
            if let key = albumKey(for: track) { groups[key, default: []].append(track) }
        }
        return groups.compactMap { key, group -> MusicAlbum? in
            let sorted = group.sorted(byMusicMetadataFrom: catalogMetadata)
            guard let first = sorted.first,
                  let metadata = catalogMetadata[first.id],
                  let title = musicCleaned(metadata.album) else { return nil }
            let artist = albumArtist(for: metadata)
            guard !isSearching || matches([title, artist]) || group.contains(where: matchesTrack) else { return nil }
            return MusicAlbum(
                id: key.id, title: title, artist: artist,
                year: musicCleaned(metadata.year), genre: musicCleaned(metadata.genre),
                artworkData: sorted.lazy.compactMap { catalogMetadata[$0.id]?.artworkData }.first,
                tracks: sorted
            )
        }
        .sorted {
            let comparison = $0.title.localizedStandardCompare($1.title)
            if comparison == .orderedSame { return $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
            return comparison == .orderedAscending
        }
    }

    private func artists(from tracks: [LibraryItem]) -> [LocalMusicArtist] {
        var groups: [String: (name: String, tracks: [LibraryItem])] = [:]
        for track in tracks {
            guard let metadata = catalogMetadata[track.id],
                  let name = musicCleaned(metadata.artist) ?? musicCleaned(metadata.albumArtist) else { continue }
            let key = normalized(name)
            groups[key, default: (name: name, tracks: [])].tracks.append(track)
        }
        return groups.compactMap { key, group -> LocalMusicArtist? in
            guard !isSearching || matches([group.name]) || group.tracks.contains(where: matchesTrack) else { return nil }
            return LocalMusicArtist(
                id: key, name: group.name,
                artworkData: group.tracks.lazy.compactMap { catalogMetadata[$0.id]?.artworkData }.first,
                tracks: group.tracks
            )
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var deleteTrackPresented: Binding<Bool> {
        Binding(get: { deletingTrack != nil }, set: { if !$0 { deletingTrack = nil } })
    }

    private var deleteTrackDialogTitle: LocalizedStringKey {
        guard let deletingTrack else { return "删除歌曲？" }
        return "删除“\(deletingTrack.displayName)”？"
    }
}

private struct LocalCollectionCard: View {
    let title: String
    let subtitle: String
    let artworkData: Data?
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ArtworkImage(data: artworkData, cornerRadius: 12, fallbackSymbol: symbol)
                .background(Color.accentColor.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
                .padding(.bottom, 3)
            Text(title).font(.headline).foregroundStyle(.primary).lineLimit(1)
            Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct LocalArtistDetailView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayerController
    let artist: LocalMusicArtist
    @State private var addToPlaylistItem: LibraryItem?

    private var tracks: [LibraryItem] {
        let available = Set(store.items(of: .music).map(\.id))
        return artist.tracks.filter { available.contains($0.id) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 18) {
                ArtworkImage(data: artist.artworkData, cornerRadius: 18, fallbackSymbol: "person.crop.circle.fill")
                    .frame(width: 156, height: 156)
                    .background(Color.accentColor.opacity(0.45), in: RoundedRectangle(cornerRadius: 18))
                Text(AppLocalization.format("%@ 首歌曲", tracks.count.formatted())).foregroundStyle(.secondary)
                Button {
                    guard let first = tracks.first else { return }
                    player.play(first, in: tracks)
                    store.markOpened(first)
                } label: { Label("播放全部", systemImage: "play.fill") }
                    .buttonStyle(.borderedProminent)
                    .disabled(tracks.isEmpty)
                MusicCollectionTrackContent(tracks: tracks, queue: tracks, addToPlaylistItem: $addToPlaylistItem)
            }
            .frame(maxWidth: YuBingMetrics.contentMaxWidth)
            .padding(.vertical, 20)
            .padding(.bottom, 76)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(artist.name)
        .sheet(item: $addToPlaylistItem) { AddToLocalPlaylistSheet(item: $0) }
    }
}

struct LocalTrackRow: View {
    @EnvironmentObject private var player: AudioPlayerController
    let item: LibraryItem
    var index: Int?
    var showsArtwork = false

    private var metadata: EmbeddedAudioMetadata? {
        player.metadataByPath[item.relativePath]
    }

    var body: some View {
        HStack(spacing: 12) {
            if showsArtwork {
                AudioArtwork(data: metadata?.artworkData, fallbackSymbol: "music.note")
                    .frame(width: 50, height: 50)
                    .background(Color.accentColor.opacity(0.45))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .accessibilityHidden(true)
            } else if let index {
                Text("\(index + 1)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 28, alignment: .trailing)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(musicCleaned(metadata?.title) ?? item.displayName)
                    .font(.body.weight(.medium))
                    .foregroundStyle(
                        player.currentItem?.id == item.id
                            ? AnyShapeStyle(Color.pink)
                            : AnyShapeStyle(Color.primary)
                    )
                    .lineLimit(1)
                Text(detailText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)
            if metadata?.isLossless == true {
                Text("Lossless")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.pink)
            }
            if player.currentItem?.id == item.id {
                Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                    .foregroundStyle(.pink)
                    .accessibilityLabel("当前歌曲")
            }
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private var detailText: String {
        let values = [metadata?.artist, metadata?.album].compactMap(musicCleaned)
        if !values.isEmpty { return values.joined(separator: " · ") }
        return musicCleaned(metadata?.qualityDescription)
            ?? "\(item.fileExtension.uppercased()) · \(item.byteCount.formattedFileSize)"
    }
}

private struct LocalPlaylistCard: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayerController
    let playlist: MusicPlaylist

    private var tracks: [LibraryItem] { store.tracks(in: playlist) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            playlistArtwork
                .aspectRatio(1, contentMode: .fit)
                .background(Color.accentColor.opacity(0.45))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
                .overlay(alignment: .topTrailing) {
                    if store.isFavorite(playlist) {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                            .padding(7)
                            .background(.thinMaterial, in: Circle())
                            .padding(7)
                    }
                }

            Text(store.displayName(for: playlist))
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(AppLocalization.format("%@ 首歌曲", tracks.count.formatted())).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .contextMenu {
            Button { store.toggleFavorite(playlist) } label: {
                Label(
                    store.isFavorite(playlist) ? "取消收藏歌单" : "收藏歌单",
                    systemImage: store.isFavorite(playlist) ? "star.slash" : "star"
                )
            }
        }
    }
    @ViewBuilder
    private var playlistArtwork: some View {
        if store.isLikedPlaylist(playlist), playlist.artworkData == nil {
            Rectangle()
                .fill(.pink.gradient)
                .overlay {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 58, weight: .semibold))
                        .foregroundStyle(.white)
                }
        } else {
            AudioArtwork(
                data: playlist.artworkData ?? tracks.compactMap { player.metadataByPath[$0.relativePath]?.artworkData }.first,
                fallbackSymbol: store.isLikedPlaylist(playlist) ? "heart.fill" : "music.note.list"
            )
        }
    }
}

private struct LocalPlaylistDetailView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayerController
    @Environment(\.dismiss) private var dismiss
    let playlist: MusicPlaylist
    @State private var addToPlaylistItem: LibraryItem?
    @State private var renameText = ""
    @State private var showsRename = false
    @State private var showsEditDetails = false
    @State private var deletingTrack: LibraryItem?
    @State private var showsDeletePlaylistConfirmation = false

    private var currentPlaylist: MusicPlaylist {
        store.musicPlaylists.first(where: { $0.id == playlist.id }) ?? playlist
    }

    private var tracks: [LibraryItem] { store.tracks(in: currentPlaylist) }

    var body: some View {
        List {
            Section {
                HStack {
                    LocalPlaylistArtworkView(playlist: currentPlaylist, side: 72)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(store.displayName(for: currentPlaylist)).font(.title2.bold())
                        Text(AppLocalization.format("%@ 首歌曲", tracks.count.formatted())).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        guard let first = tracks.first else { return }
                        player.play(first, in: tracks)
                        store.markOpened(first)
                    } label: {
                        Image(systemName: "play.fill").frame(width: 38, height: 38)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(tracks.isEmpty)
                }
                .padding(.vertical, 8)
            }

            Section("歌曲") {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, item in
                    Button {
                        player.play(item, in: tracks)
                        store.markOpened(item)
                    } label: {
                        LocalTrackRow(item: item, index: index)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            store.remove(item, from: currentPlaylist)
                        } label: {
                            Label("从歌单移除", systemImage: "minus.circle")
                        }
                        LocalTrackContextActions(
                            item: item,
                            addToPlaylistItem: $addToPlaylistItem,
                            onDelete: { deletingTrack = item }
                        )
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            deletingTrack = item
                        } label: {
                            Label("删除歌曲", systemImage: "trash")
                        }
                        Button(role: .destructive) {
                            store.remove(item, from: currentPlaylist)
                        } label: {
                            Label("从歌单移除", systemImage: "minus.circle")
                        }
                    }
                }
            }
        }
        .navigationTitle(store.displayName(for: currentPlaylist))
        .toolbar {
            ToolbarItem {
                Menu {
                    Button { store.toggleFavorite(currentPlaylist) } label: {
                        Label(
                            store.isFavorite(currentPlaylist) ? "取消收藏歌单" : "收藏歌单",
                            systemImage: store.isFavorite(currentPlaylist) ? "star.slash" : "star"
                        )
                    }
                    Button {
                        showsEditDetails = true
                    } label: {
                        Label("编辑歌单资料", systemImage: "slider.horizontal.3")
                    }
                    if !store.isLikedPlaylist(currentPlaylist) {
                        Button {
                            renameText = currentPlaylist.name
                            showsRename = true
                        } label: {
                            Label("重命名", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            showsDeletePlaylistConfirmation = true
                        } label: {
                            Label("删除歌单", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
            }
        }
        .sheet(item: $addToPlaylistItem) { AddToLocalPlaylistSheet(item: $0) }
        .sheet(isPresented: $showsEditDetails) {
            PlaylistDetailsEditor(playlist: currentPlaylist)
        }
        .confirmationDialog(
            deleteTrackDialogTitle,
            isPresented: deleteTrackPresented,
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let deletingTrack { store.delete(deletingTrack) }
                deletingTrack = nil
            }
            Button("取消", role: .cancel) { deletingTrack = nil }
        } message: {
            Text("此操作会从本地资料库中删除歌曲文件，并自动从歌单中移除。")
        }
        .confirmationDialog(
            deletePlaylistDialogTitle,
            isPresented: $showsDeletePlaylistConfirmation,
            titleVisibility: .visible
        ) {
            Button("删除歌单", role: .destructive) {
                store.delete(currentPlaylist)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("仅删除歌单列表，不会删除歌单内的歌曲文件。")
        }
        .alert("重命名歌单", isPresented: $showsRename) {
            TextField("歌单名称", text: $renameText)
            Button("取消", role: .cancel) {}
            Button("保存") { store.rename(currentPlaylist, to: renameText) }
        }
    }

    private var deleteTrackPresented: Binding<Bool> {
        Binding(
            get: { deletingTrack != nil },
            set: { if !$0 { deletingTrack = nil } }
        )
    }

    private var deleteTrackDialogTitle: String {
        guard let deletingTrack else { return "删除歌曲？" }
        return "删除“\(deletingTrack.displayName)”？"
    }

    private var deletePlaylistDialogTitle: String {
        "删除歌单“\(store.displayName(for: currentPlaylist))”？"
    }
}

private struct LocalPlaylistArtworkView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayerController
    let playlist: MusicPlaylist
    let side: CGFloat

    private var tracks: [LibraryItem] { store.tracks(in: playlist) }

    var body: some View {
        Group {
            if store.isLikedPlaylist(playlist), playlist.artworkData == nil {
                Rectangle()
                    .fill(.pink.gradient)
                    .overlay {
                        Image(systemName: "heart.fill")
                            .font(.system(size: side * 0.38, weight: .semibold))
                            .foregroundStyle(.white)
                    }
            } else {
                AudioArtwork(
                    data: playlist.artworkData ?? tracks.compactMap { player.metadataByPath[$0.relativePath]?.artworkData }.first,
                    fallbackSymbol: store.isLikedPlaylist(playlist) ? "heart.fill" : "music.note.list"
                )
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

}

private struct PlaylistDetailsEditor: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let playlist: MusicPlaylist
    @State private var name: String
    @State private var isImporterPresented = false
    @State private var photoSelection: PhotosPickerItem?

    init(playlist: MusicPlaylist) {
        self.playlist = playlist
        _name = State(initialValue: playlist.name)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("歌单名称") {
                    TextField("名称", text: $name)
                }
                Section("歌单图片") {
                    HStack(spacing: 14) {
                        LocalPlaylistArtworkView(playlist: playlist, side: 88)
                        VStack(alignment: .leading, spacing: 10) {
                            Button { isImporterPresented = true } label: {
                                Label("从文件选择图片", systemImage: "folder")
                            }
                            PhotosPicker(selection: $photoSelection, matching: .images) {
                                Label("从相册选择图片", systemImage: "photo")
                            }
                            if playlist.artworkData != nil {
                                Button(role: .destructive) {
                                    store.updateArtwork(nil, for: playlist)
                                } label: {
                                    Label("移除图片", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("编辑歌单资料")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.rename(playlist, to: name)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .fileImporter(isPresented: $isImporterPresented, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
                guard case .success(let urls) = result, let url = urls.first else { return }
                let didAccess = url.startAccessingSecurityScopedResource()
                defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) { store.updateArtwork(data, for: playlist) }
            }
            .onChange(of: photoSelection) { _, selection in
                guard let selection else { return }
                Task { @MainActor in
                    if let data = try? await selection.loadTransferable(type: Data.self) {
                        store.updateArtwork(data, for: playlist)
                    }
                    photoSelection = nil
                }
            }
        }
    }
}

struct LocalTrackContextActions: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var player: AudioPlayerController
    let item: LibraryItem
    @Binding var addToPlaylistItem: LibraryItem?
    var onDelete: (() -> Void)? = nil

    var body: some View {
        Button { player.addToQueue(item, playNext: true) } label: {
            Label("下一首播放", systemImage: "text.insert")
        }
        Button { player.addToQueue(item) } label: {
            Label("加入队列", systemImage: "text.append")
        }
        Button { store.toggleFavorite(item) } label: {
            Label(
                store.isFavorite(item) ? "取消收藏" : "收藏",
                systemImage: store.isFavorite(item) ? "star.slash" : "star"
            )
        }
        Button { addToPlaylistItem = item } label: {
            Label("添加到歌单", systemImage: "text.badge.plus")
        }
        ShareLink(item: item.url) {
            Label("分享", systemImage: "square.and.arrow.up")
        }
        if let onDelete {
            Divider()
            Button(role: .destructive, action: onDelete) {
                Label("删除歌曲", systemImage: "trash")
            }
        }
    }
}

struct AddToLocalPlaylistSheet: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let item: LibraryItem
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.orderedMusicPlaylists) { playlist in
                    Button {
                        store.add(item, to: playlist)
                        dismiss()
                    } label: {
                        HStack {
                            Label(
                                store.displayName(for: playlist),
                                systemImage: store.isLikedPlaylist(playlist) ? "heart.fill" : "music.note.list"
                            )
                            Spacer()
                            if store.contains(item, in: playlist) {
                                Image(systemName: "checkmark").foregroundStyle(.pink)
                            }
                        }
                    }
                    .disabled(store.contains(item, in: playlist))
                }

                Section("新建歌单") {
                    TextField("歌单名称", text: $newName)
                    Button("创建并添加") {
                        store.createMusicPlaylist(named: newName, initialTrack: item)
                        dismiss()
                    }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("添加到歌单")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}

func musicCleaned(_ value: String?) -> String? {
    guard let value else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

private func musicTrackIndex(_ value: String?) -> Int {
    guard let value else { return Int.max }
    return Int(value.split(separator: "/").first ?? "") ?? Int.max
}

private extension Array where Element == LibraryItem {
    func sorted(byMusicMetadataFrom metadata: [String: EmbeddedAudioMetadata]) -> [LibraryItem] {
        sorted { lhs, rhs in
            let left = metadata[lhs.relativePath]
            let right = metadata[rhs.relativePath]
            let leftDisc = musicTrackIndex(left?.discNumber)
            let rightDisc = musicTrackIndex(right?.discNumber)
            if leftDisc != rightDisc { return leftDisc < rightDisc }
            let leftTrack = musicTrackIndex(left?.trackNumber)
            let rightTrack = musicTrackIndex(right?.trackNumber)
            if leftTrack != rightTrack { return leftTrack < rightTrack }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}
