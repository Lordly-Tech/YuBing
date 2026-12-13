import Foundation
import Observation

@MainActor @Observable
final class LibraryStore {
    let paths: LibraryPaths
    let disk: LibraryDisk
    private(set) var tracks: [LocalTrack] = []
    private(set) var tracksByID: [String: LocalTrack] = [:]
    private(set) var albums: [TrackGroup] = []
    private(set) var artists: [TrackGroup] = []
    private(set) var busy = false
    private(set) var ready = false
    private(set) var notice: String?
    private(set) var preferences: LibraryPreferences
    var failure: String?
    @ObservationIgnored private var idleWaiters: [CheckedContinuation<Void, Never>] = []

    init(paths: LibraryPaths = LibraryPaths()) {
        self.paths = paths
        disk = LibraryDisk(paths: paths)
        let saved = (try? Data(contentsOf: paths.preferences)).flatMap { try? JSONDecoder().decode(LibraryPreferences.self, from: $0) }
        preferences = saved ?? LibraryPreferences.migrate()
        if saved == nil, !FileManager.default.fileExists(atPath: paths.preferences.path) { persist() }
    }

    var favorites: [LocalTrack] { tracks.filter { preferences.favorites.contains($0.id) } }
    var recent: [LocalTrack] { preferences.recent.compactMap { tracksByID[$0] } }
    var playlists: [LocalPlaylist] { preferences.playlists }

    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { finishOperation() }
        do { apply(try await disk.index()) }
        catch is CancellationError { return }
        catch { failure = error.localizedDescription }
    }

    func importFiles(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        // A document can open while the initial index or a different import is running.
        while busy {
            await withCheckedContinuation { idleWaiters.append($0) }
            if Task.isCancelled { return }
        }
        guard !Task.isCancelled else { return }
        busy = true
        defer { finishOperation() }
        do {
            let report = try await disk.importSelections(urls)
            apply(try await disk.index())
            if report.added + report.existing == 0 {
                failure = ([LocalFileError.noSupportedMusic.localizedDescription] + Array(report.failed.prefix(3))).joined(separator: "\n")
            } else {
                var text = String(localized: "已添加 \(report.added) 首歌曲")
                if report.existing > 0 { text += " · " + String(localized: "\(report.existing) 首已在曲库") }
                if !report.failed.isEmpty {
                    text += " · " + String(localized: "\(report.failed.count) 个文件未导入")
                    failure = report.failed.prefix(5).joined(separator: "\n")
                }
                notice = text
            }
        } catch is CancellationError { return }
        catch { failure = error.localizedDescription }
    }

    func dismissNotice() { notice = nil }

    private func finishOperation() {
        busy = false
        let waiters = idleWaiters
        idleWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }

    private func apply(_ result: LibraryDisk.Catalog) {
        if result.complete {
            tracks = result.tracks
        } else {
            let latest = Dictionary(uniqueKeysWithValues: result.tracks.map { ($0.id, $0) })
            tracks = tracksByID.merging(latest) { _, new in new }.values.sorted(by: LocalTrack.inTitleOrder)
            notice = String(localized: "部分文件暂时不可读，已保留原曲库。")
        }
        tracksByID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        albums = TrackGroup.albums(from: tracks)
        artists = TrackGroup.artists(from: tracks)
        ready = true
    }

    func isFavorite(_ track: LocalTrack) -> Bool { preferences.favorites.contains(track.id) }

    func toggleFavorite(_ track: LocalTrack) {
        if !preferences.favorites.insert(track.id).inserted { preferences.favorites.remove(track.id) }
        persist()
    }

    func recordPlayback(_ track: LocalTrack) {
        guard preferences.recent.first != track.id else { return }
        preferences.recent.removeAll { $0 == track.id }
        preferences.recent.insert(track.id, at: 0)
        preferences.recent = Array(preferences.recent.prefix(60))
        persist()
    }

    func playlist(_ id: UUID) -> LocalPlaylist? { playlists.first { $0.id == id } }
    func songs(in playlist: LocalPlaylist) -> [LocalTrack] { playlist.trackPaths.compactMap { tracksByID[$0] } }

    @discardableResult
    func newPlaylist(_ name: String, including track: LocalTrack? = nil) -> UUID? {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        guard !name.isEmpty else { return nil }
        let list = LocalPlaylist(name: name, trackPaths: track.map { [$0.id] } ?? [])
        preferences.playlists.insert(list, at: 0)
        persist()
        return list.id
    }

    func renamePlaylist(_ id: UUID, to name: String) {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        guard !name.isEmpty, let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        preferences.playlists[index].name = name
        persist()
    }

    func deletePlaylist(_ id: UUID) {
        preferences.playlists.removeAll { $0.id == id }
        persist()
    }

    func add(_ track: LocalTrack, to playlist: LocalPlaylist) {
        guard let index = playlists.firstIndex(where: { $0.id == playlist.id }),
              !preferences.playlists[index].trackPaths.contains(track.id) else { return }
        preferences.playlists[index].trackPaths.append(track.id)
        persist()
    }

    func remove(_ track: LocalTrack, from playlist: LocalPlaylist) {
        guard let index = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        preferences.playlists[index].trackPaths.removeAll { $0 == track.id }
        persist()
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
            try JSONEncoder().encode(preferences).write(to: paths.preferences, options: .atomic)
        } catch { failure = error.localizedDescription }
    }
}
