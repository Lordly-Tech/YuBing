import Combine
import Foundation

struct LibraryAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

struct MusicPlaylist: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var trackPaths: [String]
    var artworkData: Data?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        trackPaths: [String] = [],
        artworkData: Data? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.trackPaths = trackPaths
        self.artworkData = artworkData
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var items: [LibraryItem] = []
    @Published private(set) var favoritePaths: Set<String>
    @Published private(set) var recentPaths: [String]
    @Published private(set) var musicPlaylists: [MusicPlaylist]
    @Published private(set) var favoriteMusicPlaylistIDs: Set<UUID>
    @Published private(set) var likedPlaylistID: UUID
    @Published var alert: LibraryAlert?

    static let likedPlaylistName = "我喜欢"

    let libraryURL: URL

    private let fileManager = FileManager.default
    private let favoritesKey = "folio.favoritePaths"
    private let recentsKey = "folio.recentPaths"
    private let musicPlaylistsKey = "yubing.musicPlaylists"
    private let favoriteMusicPlaylistsKey = "yubing.favoriteMusicPlaylistIDs"
    private let likedPlaylistIDKey = "yubing.likedMusicPlaylistID"

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        libraryURL = documents.appendingPathComponent("YuBing Library", isDirectory: true)
        favoritePaths = Set(UserDefaults.standard.stringArray(forKey: favoritesKey) ?? [])
        recentPaths = UserDefaults.standard.stringArray(forKey: recentsKey) ?? []
        var playlists = Self.loadMusicPlaylists(key: musicPlaylistsKey)
        let storedLikedID = UserDefaults.standard.string(forKey: likedPlaylistIDKey)
            .flatMap { UUID(uuidString: $0) }
        if let storedLikedID, playlists.contains(where: { $0.id == storedLikedID }) {
            likedPlaylistID = storedLikedID
        } else if let existing = playlists.first(where: { $0.name == Self.likedPlaylistName }) {
            likedPlaylistID = existing.id
        } else {
            let liked = MusicPlaylist(name: Self.likedPlaylistName)
            playlists.insert(liked, at: 0)
            likedPlaylistID = liked.id
        }
        musicPlaylists = playlists
        favoriteMusicPlaylistIDs = Set(
            (UserDefaults.standard.stringArray(forKey: favoriteMusicPlaylistsKey) ?? [])
                .compactMap { UUID(uuidString: $0) }
        )
        UserDefaults.standard.set(likedPlaylistID.uuidString, forKey: likedPlaylistIDKey)
        persistMusicPlaylists()

        do {
            try fileManager.createDirectory(at: libraryURL, withIntermediateDirectories: true)
            try seedWelcomeFileIfNeeded()
            items = Self.scanLibrary(at: libraryURL)
            pruneMissingPlaylistTracks()
            adoptFavoritedTracksIntoLikedPlaylist()
        } catch {
            alert = LibraryAlert(title: AppLocalization.string("无法打开资料库"), message: error.localizedDescription)
        }
    }

    var favorites: [LibraryItem] {
        items.filter { favoritePaths.contains($0.relativePath) }
    }

    var recents: [LibraryItem] {
        recentPaths.compactMap { path in items.first(where: { $0.relativePath == path }) }
    }

    var totalBytes: Int64 {
        items.filter { !$0.isDirectory }.reduce(0) { $0 + $1.byteCount }
    }

    func items(of kind: LibraryKind) -> [LibraryItem] {
        items.filter { $0.kind == kind }
    }

    func tracks(in playlist: MusicPlaylist) -> [LibraryItem] {
        playlist.trackPaths.compactMap { path in
            items.first { $0.relativePath == path && $0.kind == .music }
        }
    }

    func contains(_ item: LibraryItem, in playlist: MusicPlaylist) -> Bool {
        playlist.trackPaths.contains(item.relativePath)
    }

    func isFavorite(_ playlist: MusicPlaylist) -> Bool {
        favoriteMusicPlaylistIDs.contains(playlist.id)
    }

    var likedPlaylist: MusicPlaylist? {
        musicPlaylists.first { $0.id == likedPlaylistID }
    }

    var orderedMusicPlaylists: [MusicPlaylist] {
        guard let likedIndex = musicPlaylists.firstIndex(where: { $0.id == likedPlaylistID }) else {
            return musicPlaylists
        }
        var ordered = musicPlaylists
        let liked = ordered.remove(at: likedIndex)
        ordered.insert(liked, at: 0)
        return ordered
    }

    func isLikedPlaylist(_ playlist: MusicPlaylist) -> Bool {
        playlist.id == likedPlaylistID
    }

    func displayName(for playlist: MusicPlaylist) -> String {
        isLikedPlaylist(playlist)
            ? AppLocalization.string(Self.likedPlaylistName)
            : playlist.name
    }

    func createMusicPlaylist(named name: String, initialTrack: LibraryItem? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            alert = LibraryAlert(title: AppLocalization.string("名称不可用"), message: AppLocalization.string("歌单名称不能为空。"))
            return
        }
        let initialPaths = initialTrack.map { [$0.relativePath] } ?? []
        musicPlaylists.insert(MusicPlaylist(name: trimmed, trackPaths: initialPaths), at: 0)
        persistMusicPlaylists()
    }

    func rename(_ playlist: MusicPlaylist, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            alert = LibraryAlert(title: AppLocalization.string("名称不可用"), message: AppLocalization.string("歌单名称不能为空。"))
            return
        }
        guard let index = musicPlaylists.firstIndex(where: { $0.id == playlist.id }) else { return }
        musicPlaylists[index].name = trimmed
        musicPlaylists[index].updatedAt = Date()
        persistMusicPlaylists()
    }

    func updateArtwork(_ data: Data?, for playlist: MusicPlaylist) {
        guard let index = musicPlaylists.firstIndex(where: { $0.id == playlist.id }) else { return }
        musicPlaylists[index].artworkData = data
        musicPlaylists[index].updatedAt = Date()
        persistMusicPlaylists()
    }

    func delete(_ playlist: MusicPlaylist) {
        guard !isLikedPlaylist(playlist) else { return }
        musicPlaylists.removeAll { $0.id == playlist.id }
        favoriteMusicPlaylistIDs.remove(playlist.id)
        persistMusicPlaylists()
        persistFavoriteMusicPlaylists()
    }

    func toggleFavorite(_ playlist: MusicPlaylist) {
        if favoriteMusicPlaylistIDs.contains(playlist.id) {
            favoriteMusicPlaylistIDs.remove(playlist.id)
        } else {
            favoriteMusicPlaylistIDs.insert(playlist.id)
        }
        persistFavoriteMusicPlaylists()
    }

    func add(_ item: LibraryItem, to playlist: MusicPlaylist) {
        guard item.kind == .music,
              let index = musicPlaylists.firstIndex(where: { $0.id == playlist.id }) else { return }
        guard !musicPlaylists[index].trackPaths.contains(item.relativePath) else { return }
        musicPlaylists[index].trackPaths.append(item.relativePath)
        musicPlaylists[index].updatedAt = Date()
        persistMusicPlaylists()
        if playlist.id == likedPlaylistID, !favoritePaths.contains(item.relativePath) {
            favoritePaths.insert(item.relativePath)
            persistState()
            objectWillChange.send()
        }
    }

    func remove(_ item: LibraryItem, from playlist: MusicPlaylist) {
        guard let index = musicPlaylists.firstIndex(where: { $0.id == playlist.id }) else { return }
        musicPlaylists[index].trackPaths.removeAll { $0 == item.relativePath }
        musicPlaylists[index].updatedAt = Date()
        persistMusicPlaylists()
        if playlist.id == likedPlaylistID, favoritePaths.contains(item.relativePath) {
            favoritePaths.remove(item.relativePath)
            persistState()
            objectWillChange.send()
        }
    }

    func children(of folder: URL) -> [LibraryItem] {
        let normalizedFolder = folder.standardizedFileURL
        return items.filter { item in
            item.url.deletingLastPathComponent().standardizedFileURL == normalizedFolder
        }
    }

    func isFavorite(_ item: LibraryItem) -> Bool {
        favoritePaths.contains(item.relativePath)
    }

    func refresh() {
        items = Self.scanLibrary(at: libraryURL)
        favoritePaths = favoritePaths.filter { path in items.contains(where: { $0.relativePath == path }) }
        recentPaths = recentPaths.filter { path in items.contains(where: { $0.relativePath == path }) }
        pruneMissingPlaylistTracks()
        adoptFavoritedTracksIntoLikedPlaylist()
        persistState()
    }

    /// Copies local audio and its companion lyrics without modifying the source files.
    @discardableResult
    func importMusicFiles(_ urls: [URL]) -> [LibraryItem] {
        let lyricExtensions: Set<String> = ["lrc", "yrc", "tlrc", "tyrc"]
        var failures: [String] = []
        var importedLyrics: [URL] = []

        func copy(_ source: URL, to destination: URL) -> Bool {
            let didAccess = source.startAccessingSecurityScopedResource()
            defer { if didAccess { source.stopAccessingSecurityScopedResource() } }
            do {
                guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    failures.append("\(source.lastPathComponent)：\(AppLocalization.string("仅支持本地音频和歌词文件。"))")
                    return false
                }
                try fileManager.copyItem(at: source, to: destination)
                return true
            } catch {
                failures.append("\(source.lastPathComponent)：\(error.localizedDescription)")
                return false
            }
        }

        func stem(_ url: URL) -> String {
            url.deletingPathExtension().lastPathComponent.lowercased()
        }

        func matchesLyrics(_ lyric: URL, to audio: URL) -> Bool {
            let audioStem = stem(audio)
            let lyricStem = stem(lyric)
            return lyricStem == audioStem || ["translation", "translated", "trans", "zh"].contains {
                lyricStem == "\(audioStem).\($0)"
            }
        }

        let files = urls.filter { url in
            let ext = url.pathExtension.lowercased()
            if url.isFileURL, !url.hasDirectoryPath,
               LibraryItem.musicExtensions.contains(ext) || lyricExtensions.contains(ext) {
                return true
            }
            failures.append("\(url.lastPathComponent)：\(AppLocalization.string("仅支持本地音频和歌词文件。"))")
            return false
        }
        let existingAudio = items(of: .music).map(\.url)
        let audioFiles = files.filter { LibraryItem.musicExtensions.contains($0.pathExtension.lowercased()) }
        let lyrics = files.filter { lyricExtensions.contains($0.pathExtension.lowercased()) }
        var destinationBySource: [URL: URL] = [:]
        var foldersBySourceGroup: [URL: URL] = [:]

        for source in audioFiles {
            let group = source.deletingLastPathComponent().appendingPathComponent(stem(source))
            let primaryDestination = libraryURL.appendingPathComponent(source.lastPathComponent)
            var directory = foldersBySourceGroup[group] ?? libraryURL
            let claimedStems = existingAudio + Array(destinationBySource.values)
            let rootStemIsClaimed = claimedStems.contains {
                $0.deletingLastPathComponent() == libraryURL && stem($0) == stem(source)
            }
            if foldersBySourceGroup[group] == nil, rootStemIsClaimed || fileManager.fileExists(atPath: primaryDestination.path) {
                // Isolate a second copy so its same-name lyric files still match.
                let folderName = source.deletingPathExtension().lastPathComponent
                directory = uniqueDestination(in: libraryURL, named: folderName)
                do {
                    try fileManager.createDirectory(at: directory, withIntermediateDirectories: false)
                } catch {
                    failures.append("\(source.lastPathComponent)：\(error.localizedDescription)")
                    continue
                }
            }
            let destination = directory.appendingPathComponent(source.lastPathComponent)
            if copy(source, to: destination) {
                foldersBySourceGroup[group] = directory
                destinationBySource[source] = destination
            }
        }

        let allAudio = existingAudio + Array(destinationBySource.values)
        for lyric in lyrics {
            let batchMatch = audioFiles.filter {
                $0.deletingLastPathComponent() == lyric.deletingLastPathComponent()
                    && matchesLyrics(lyric, to: $0)
            }.max { stem($0).count < stem($1).count }
            let folder: URL
            if let batchMatch {
                guard let importedAudio = destinationBySource[batchMatch] else { continue }
                folder = importedAudio.deletingLastPathComponent()
            } else {
                let matches = Set(allAudio.filter { matchesLyrics(lyric, to: $0) }.map { $0.deletingLastPathComponent() })
                guard matches.count <= 1 else {
                    failures.append("\(lyric.lastPathComponent)：\(AppLocalization.string("找到多首同名歌曲，请将音频和歌词一起导入。"))")
                    continue
                }
                folder = matches.first ?? libraryURL
            }
            let destination = folder.appendingPathComponent(lyric.lastPathComponent)
            if copy(lyric, to: destination) { importedLyrics.append(destination) }
        }

        refresh()
        if !failures.isEmpty {
            alert = LibraryAlert(title: AppLocalization.string("部分文件未能导入"), message: failures.joined(separator: "\n"))
        }
        guard !importedLyrics.isEmpty else { return [] }
        let lyricsByFolder = Dictionary(grouping: importedLyrics, by: { $0.deletingLastPathComponent() })
        return items(of: .music).filter { item in
            let directory = item.url.deletingLastPathComponent()
            return lyricsByFolder[directory]?.contains { matchesLyrics($0, to: item.url) } ?? false
        }
    }

    func importFiles(_ urls: [URL], into folder: URL? = nil) {
        let destinationFolder = folder ?? libraryURL
        var failures: [String] = []

        for sourceURL in urls {
            let didAccess = sourceURL.startAccessingSecurityScopedResource()
            defer { if didAccess { sourceURL.stopAccessingSecurityScopedResource() } }

            do {
                let destination = uniqueDestination(in: destinationFolder, named: sourceURL.lastPathComponent)
                try fileManager.copyItem(at: sourceURL, to: destination)
            } catch {
                failures.append("\(sourceURL.lastPathComponent)：\(error.localizedDescription)")
            }
        }

        refresh()
        if !failures.isEmpty {
            alert = LibraryAlert(title: AppLocalization.string("部分文件未能导入"), message: failures.joined(separator: "\n"))
        }
    }

    func importData(_ data: Data, suggestedName: String, into folder: URL? = nil) {
        do {
            let destination = uniqueDestination(in: folder ?? libraryURL, named: suggestedName)
            try data.write(to: destination, options: .atomic)
            refresh()
        } catch {
            alert = LibraryAlert(title: AppLocalization.string("导入失败"), message: error.localizedDescription)
        }
    }

    func importFile(_ sourceURL: URL, suggestedName: String, into folder: URL? = nil) {
        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer { if didAccess { sourceURL.stopAccessingSecurityScopedResource() } }

        do {
            let destination = uniqueDestination(in: folder ?? libraryURL, named: suggestedName)
            try fileManager.copyItem(at: sourceURL, to: destination)
            refresh()
        } catch {
            alert = LibraryAlert(title: AppLocalization.string("导入失败"), message: error.localizedDescription)
        }
    }

    func createFolder(named name: String, in folder: URL) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/") else {
            alert = LibraryAlert(title: AppLocalization.string("名称不可用"), message: AppLocalization.string("文件夹名称不能为空或包含斜杠。"))
            return
        }
        do {
            try fileManager.createDirectory(
                at: uniqueDestination(in: folder, named: trimmed),
                withIntermediateDirectories: false
            )
            refresh()
        } catch {
            alert = LibraryAlert(title: AppLocalization.string("无法新建文件夹"), message: error.localizedDescription)
        }
    }

    func rename(_ item: LibraryItem, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/") else {
            alert = LibraryAlert(title: AppLocalization.string("名称不可用"), message: AppLocalization.string("名称不能为空或包含斜杠。"))
            return
        }

        let finalName: String
        if item.isDirectory || (trimmed as NSString).pathExtension.isEmpty {
            finalName = item.isDirectory ? trimmed : "\(trimmed).\(item.fileExtension)"
        } else {
            finalName = trimmed
        }
        let destination = item.url.deletingLastPathComponent().appendingPathComponent(finalName, isDirectory: item.isDirectory)
        guard destination.standardizedFileURL != item.url.standardizedFileURL else { return }
        guard !fileManager.fileExists(atPath: destination.path) else {
            alert = LibraryAlert(title: AppLocalization.string("名称已存在"), message: AppLocalization.string("当前文件夹中已有同名项目。"))
            return
        }

        do {
            let oldPrefix = item.relativePath
            try fileManager.moveItem(at: item.url, to: destination)
            let newPrefix = relativePath(for: destination)
            replacePathPrefix(oldPrefix, with: newPrefix)
            refresh()
        } catch {
            alert = LibraryAlert(title: AppLocalization.string("重命名失败"), message: error.localizedDescription)
        }
    }

    func move(_ item: LibraryItem, to folder: URL) {
        guard !folder.standardizedFileURL.path.hasPrefix(item.url.standardizedFileURL.path + "/") else {
            alert = LibraryAlert(title: AppLocalization.string("无法移动"), message: AppLocalization.string("文件夹不能移入自身。"))
            return
        }
        let destination = uniqueDestination(in: folder, named: item.name)
        do {
            let oldPrefix = item.relativePath
            try fileManager.moveItem(at: item.url, to: destination)
            replacePathPrefix(oldPrefix, with: relativePath(for: destination))
            refresh()
        } catch {
            alert = LibraryAlert(title: AppLocalization.string("移动失败"), message: error.localizedDescription)
        }
    }

    func delete(_ item: LibraryItem) {
        do {
            try fileManager.removeItem(at: item.url)
            favoritePaths = favoritePaths.filter { !$0.hasPrefix(item.relativePath) }
            recentPaths.removeAll { $0.hasPrefix(item.relativePath) }
            refresh()
        } catch {
            alert = LibraryAlert(title: AppLocalization.string("删除失败"), message: error.localizedDescription)
        }
    }

    func toggleFavorite(_ item: LibraryItem) {
        if favoritePaths.contains(item.relativePath) {
            favoritePaths.remove(item.relativePath)
            removeFromLikedPlaylist(item)
        } else {
            favoritePaths.insert(item.relativePath)
            addToLikedPlaylist(item)
        }
        persistState()
        objectWillChange.send()
    }

    private func addToLikedPlaylist(_ item: LibraryItem) {
        guard item.kind == .music,
              let index = musicPlaylists.firstIndex(where: { $0.id == likedPlaylistID }),
              !musicPlaylists[index].trackPaths.contains(item.relativePath) else { return }
        musicPlaylists[index].trackPaths.append(item.relativePath)
        musicPlaylists[index].updatedAt = Date()
        persistMusicPlaylists()
    }

    private func removeFromLikedPlaylist(_ item: LibraryItem) {
        guard let index = musicPlaylists.firstIndex(where: { $0.id == likedPlaylistID }),
              musicPlaylists[index].trackPaths.contains(item.relativePath) else { return }
        musicPlaylists[index].trackPaths.removeAll { $0 == item.relativePath }
        musicPlaylists[index].updatedAt = Date()
        persistMusicPlaylists()
    }

    private func adoptFavoritedTracksIntoLikedPlaylist() {
        guard let index = musicPlaylists.firstIndex(where: { $0.id == likedPlaylistID }) else { return }
        let favoritedMusicPaths = items
            .filter { $0.kind == .music && favoritePaths.contains($0.relativePath) }
            .map(\.relativePath)
        let missing = favoritedMusicPaths.filter { !musicPlaylists[index].trackPaths.contains($0) }
        guard !missing.isEmpty else { return }
        musicPlaylists[index].trackPaths.append(contentsOf: missing)
        musicPlaylists[index].updatedAt = Date()
        persistMusicPlaylists()
    }

    func markOpened(_ item: LibraryItem) {
        recentPaths.removeAll { $0 == item.relativePath }
        recentPaths.insert(item.relativePath, at: 0)
        recentPaths = Array(recentPaths.prefix(30))
        persistState()
        objectWillChange.send()
    }

    func relativePath(for url: URL) -> String {
        let rootPath = libraryURL.standardizedFileURL.path
        let itemPath = url.standardizedFileURL.path
        guard itemPath.hasPrefix(rootPath) else { return url.lastPathComponent }
        return String(itemPath.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/\\"))
    }

    private func uniqueDestination(in folder: URL, named originalName: String) -> URL {
        let proposed = folder.appendingPathComponent(originalName)
        guard fileManager.fileExists(atPath: proposed.path) else { return proposed }

        let ext = (originalName as NSString).pathExtension
        let stem = (originalName as NSString).deletingPathExtension
        var index = 2
        while true {
            let name = ext.isEmpty ? "\(stem) \(index)" : "\(stem) \(index).\(ext)"
            let candidate = folder.appendingPathComponent(name)
            if !fileManager.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }

    private func replacePathPrefix(_ oldPrefix: String, with newPrefix: String) {
        favoritePaths = Set(favoritePaths.map { path in
            path.hasPrefix(oldPrefix) ? newPrefix + path.dropFirst(oldPrefix.count) : path
        })
        recentPaths = recentPaths.map { path in
            path.hasPrefix(oldPrefix) ? newPrefix + path.dropFirst(oldPrefix.count) : path
        }
        musicPlaylists = musicPlaylists.map { playlist in
            var playlist = playlist
            let paths = playlist.trackPaths.map { path in
                path.hasPrefix(oldPrefix) ? newPrefix + path.dropFirst(oldPrefix.count) : path
            }
            if paths != playlist.trackPaths {
                playlist.trackPaths = paths
                playlist.updatedAt = Date()
            }
            return playlist
        }
        persistMusicPlaylists()
        persistState()
    }

    private func persistState() {
        UserDefaults.standard.set(Array(favoritePaths), forKey: favoritesKey)
        UserDefaults.standard.set(recentPaths, forKey: recentsKey)
    }

    private func persistMusicPlaylists() {
        if let data = try? JSONEncoder().encode(musicPlaylists) {
            UserDefaults.standard.set(data, forKey: musicPlaylistsKey)
        }
    }

    private func persistFavoriteMusicPlaylists() {
        UserDefaults.standard.set(
            favoriteMusicPlaylistIDs.map(\.uuidString),
            forKey: favoriteMusicPlaylistsKey
        )
    }

    private func pruneMissingPlaylistTracks() {
        let availableMusicPaths = Set(items.filter { $0.kind == .music }.map(\.relativePath))
        var changed = false
        musicPlaylists = musicPlaylists.map { playlist in
            var playlist = playlist
            let paths = playlist.trackPaths.filter { availableMusicPaths.contains($0) }
            if paths != playlist.trackPaths {
                playlist.trackPaths = paths
                playlist.updatedAt = Date()
                changed = true
            }
            return playlist
        }
        favoriteMusicPlaylistIDs = favoriteMusicPlaylistIDs.filter { id in
            musicPlaylists.contains { $0.id == id }
        }
        if !musicPlaylists.contains(where: { $0.id == likedPlaylistID }) {
            musicPlaylists.insert(MusicPlaylist(id: likedPlaylistID, name: Self.likedPlaylistName), at: 0)
            changed = true
        }
        if changed { persistMusicPlaylists() }
        persistFavoriteMusicPlaylists()
    }

    private static func loadMusicPlaylists(key: String) -> [MusicPlaylist] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let playlists = try? JSONDecoder().decode([MusicPlaylist].self, from: data) else {
            return []
        }
        return playlists
    }

    private func seedWelcomeFileIfNeeded() throws {
        let existing = try fileManager.contentsOfDirectory(atPath: libraryURL.path)
        guard existing.isEmpty,
              let sample = Bundle.main.url(forResource: "Welcome", withExtension: "txt") else { return }
        try fileManager.copyItem(at: sample, to: libraryURL.appendingPathComponent("欢迎使用 鱼饼.txt"))
    }

    private static func scanLibrary(at root: URL) -> [LibraryItem] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .nameKey]
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var result: [LibraryItem] = []
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: keys) else { continue }
            let isDirectory = values.isDirectory ?? false
            let rootPath = root.standardizedFileURL.path
            let path = url.standardizedFileURL.path
            let relative = String(path.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/\\"))
            result.append(
                LibraryItem(
                    url: url,
                    name: values.name ?? url.lastPathComponent,
                    kind: LibraryItem.classify(url: url, isDirectory: isDirectory),
                    byteCount: Int64(values.fileSize ?? 0),
                    modifiedAt: values.contentModificationDate ?? .distantPast,
                    isDirectory: isDirectory,
                    relativePath: relative
                )
            )
        }
        return result
    }
}
