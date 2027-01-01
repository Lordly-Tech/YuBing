import AVFoundation
import Combine
import Foundation
import WatchConnectivity

@MainActor
final class WatchConnectivityStore: NSObject, ObservableObject {
    @Published private(set) var isPhoneReachable = false
    private var isActivating = false
    @Published private(set) var phoneRecent: [WatchRecentTrack]?
    private var phoneRecentDate: TimeInterval = 0
    @Published var message: String?
    @Published private(set) var offlineTracks: [Int64: WatchOfflineTrack] = [:]
    @Published private(set) var downloads: [Int64: WatchTransferUpdate] = [:]
    private var downloadsURL: URL { musicDirectory.appendingPathComponent("downloads.json") }
    @Published private(set) var libraryRevision = 0
    @Published private(set) var lyricRevision = 0
    private static let historyKey = "watch.recentTrackIDs"
    private var localHistory: [Int64] = []
    private var favoriteChanges = WatchFavoriteChanges()
    private var pendingFavorites = Set<Int64>()
    private(set) var catalog = WatchCatalog()
    private(set) var localSongs: [WatchSong] = []
    var canSync: Bool { catalog.tracks.contains { offlineTracks[$0.id] == nil } }
    var songs: [WatchSong] { localSongs }
    private var catalogURL: URL { musicDirectory.appendingPathComponent("catalog.json") }

    private nonisolated static let musicDirectory: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = support.appendingPathComponent("OfflineMusic", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()
    private var musicDirectory: URL { Self.musicDirectory }

    override init() {
        super.init()
        if let data = try? Data(contentsOf: catalogURL),
           let saved = try? JSONDecoder().decode(WatchCatalog.self, from: data) { catalog = saved }
        if let data = UserDefaults.standard.data(forKey: "watch.favoriteChanges"),
           let pending = try? JSONDecoder().decode(WatchFavoriteChanges.self, from: data) {
            favoriteChanges = pending
            pendingFavorites = Set(pending.values.keys)
            favoriteChanges.reconcile(&catalog)
        }
        if let data = UserDefaults.standard.data(forKey: Self.historyKey),
           let ids = try? JSONDecoder().decode([Int64].self, from: data) {
            localHistory = ids
        }
        refreshDownloadedTracks()
        if let data = try? Data(contentsOf: downloadsURL),
           let saved = try? JSONDecoder().decode([Int64: WatchTransferUpdate].self, from: data) {
            downloads = saved
            for id in saved.keys where offlineTracks[id] != nil {
                downloads[id]?.phase = .installed
                downloads[id]?.fraction = 1
            }
        }
    }

    func activate() {
        guard WCSession.isSupported(), !isActivating else { return }
        let session = WCSession.default
        session.delegate = self
        if session.activationState == .activated {
            updateConnection(session)
        } else if session.activationState == .notActivated {
            isActivating = true
            session.activate()
        }
    }

    private func updateConnection(_ session: WCSession) {
        guard session.activationState == .activated, session.isCompanionAppInstalled else {
            isPhoneReachable = false
            return
        }
        let becameReachable = !isPhoneReachable && session.isReachable
        isPhoneReachable = session.isReachable
        readRecentPayload(session.receivedApplicationContext)
        flushFavorites()
        if becameReachable { sendToPhone(.init(action: .catalog)) }
    }

    func refreshPhoneRecent(onFailure: (@MainActor @Sendable () -> Void)? = nil) {
        guard isPhoneReachable else {
            activate()
            return
        }
        if !sendToPhone(.init(action: .recent), onFailure: onFailure) { onFailure?() }
    }

    nonisolated private func readRecentPayload(_ payload: [String: Any]) {
        guard let data = payload[WatchRecentTrack.contextKey] as? Data,
              let date = payload[WatchRecentTrack.dateKey] as? TimeInterval,
              let tracks = try? PropertyListDecoder().decode([WatchRecentTrack].self, from: data) else { return }
        Task { @MainActor [weak self] in
            guard let self, date > self.phoneRecentDate else { return }
            self.phoneRecentDate = date
            var seen = Set<Int64>()
            self.phoneRecent = Array(tracks.filter { seen.insert($0.id).inserted }.prefix(WatchRecentTrack.limit))
        }
    }

    func missingDownloads(_ ids: [Int64]?) -> [Int64] {
        (ids ?? catalog.tracks.map(\.id)).filter {
            offlineTracks[$0] == nil && (downloads[$0] == nil || downloads[$0]?.phase == .failed || downloads[$0]?.phase == .installed)
        }
    }

    private func saveDownloads() {
        try? JSONEncoder().encode(downloads).write(to: downloadsURL, options: .atomic)
    }

    private func finishDownload(_ id: Int64, success: Bool) {
        guard var item = downloads[id], item.phase != .installed else { return }
        item.phase = success ? .installed : .failed
        item.fraction = success ? 1 : 0
        downloads[id] = item
        saveDownloads()
    }

    nonisolated private func readTransfer(_ payload: [String: Any]) {
        guard let data = payload[WatchTransferUpdate.key] as? Data,
              let event = try? JSONDecoder().decode(WatchTransferUpdate.self, from: data) else { return }
        Task { @MainActor [weak self] in
            guard let self, var item = downloads[event.id], item.requestID == event.requestID else { return }
            item.receive(event)
            downloads[event.id] = item
            if event.phase == .failed { saveDownloads() }
        }
    }

    @discardableResult
    func requestDownloads(_ ids: [Int64]) -> Bool {
        let missing = missingDownloads(ids)
        guard !missing.isEmpty else { return false }
        let token = UUID()
        var next = downloads.filter { $0.value.phase != .installed }
        for start in stride(from: 0, to: missing.count, by: 500) {
            let batch = Array(missing.dropFirst(start).prefix(500))
            let sent = sendToPhone(.init(action: .syncOffline, trackIDs: batch, requestID: token))
            if !sent { activate() }
            for id in batch {
                next[id] = WatchTransferUpdate(requestID: token, id: id, phase: sent ? .waiting : .failed)
            }
        }
        downloads = next
        saveDownloads()
        return true
    }

    @discardableResult
    private func sendToPhone(
        _ command: WatchMusicCommand,
        onFailure: (@MainActor @Sendable () -> Void)? = nil
    ) -> Bool {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isCompanionAppInstalled,
              let data = try? JSONEncoder().encode(command) else { return false }
        let session = WCSession.default
        let payload = ["watchMusicCommand": data]
        switch command.action {
        case .favorite, .syncOffline:
            session.transferUserInfo(payload)
        case .catalog, .recent:
            guard session.isReachable else { return false }
            // Background refreshes are optional. Only the import screen can request feedback.
            session.sendMessage(payload, replyHandler: nil) { _ in
                guard let onFailure else { return }
                Task { @MainActor in onFailure() }
            }
        }
        return true
    }

    private func refreshDownloadedTracks() {
        let files = (try? FileManager.default.contentsOfDirectory(at: musicDirectory, includingPropertiesForKeys: nil)) ?? []
        var tracks: [Int64: WatchOfflineTrack] = [:]
        for file in files where file.lastPathComponent.hasPrefix("incoming-") {
            if let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
               date.timeIntervalSinceNow < -7 * 86400 { try? FileManager.default.removeItem(at: file) }
        }
        for file in files where file.pathExtension == "json" {
            guard let id = Int64(file.deletingPathExtension().lastPathComponent),
                  let data = try? Data(contentsOf: file),
                  let item = try? JSONDecoder().decode(WatchOfflineTrack.self, from: data), item.id == id,
                  FileManager.default.isReadableFile(atPath: musicDirectory.appendingPathComponent(item.audioName).path)
            else { continue }
            tracks[id] = item
        }
        offlineTracks = tracks
        rebuildQueue()
    }

    private func rebuildQueue() {
        lyricRevision &+= 1
        localSongs = offlineTracks.values.map { song($0.track) }.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        libraryRevision &+= 1
    }

    private func receiveCatalog(_ data: Data) {
        guard let next = try? JSONDecoder().decode(WatchCatalog.self, from: data),
              next.updatedAt >= catalog.updatedAt else { return }
        catalog = next
        favoriteChanges.reconcile(&catalog)
        pendingFavorites.formIntersection(favoriteChanges.values.keys)
        saveCatalog()
        libraryRevision &+= 1
    }

    func isFavorite(_ id: Int64) -> Bool {
        catalog.playlists.first { $0.id == 0 }?.tracks.contains(id) == true
    }

    func toggleFavorite(_ id: Int64) {
        let liked = !isFavorite(id)
        let token = UUID()
        pendingFavorites.insert(id)
        favoriteChanges.record(id, enabled: liked, token: token)
        catalog.setFavorite(id, enabled: liked)
        saveCatalog()
        flushFavorites()
        libraryRevision &+= 1
    }

    // A local favorite must also work before WatchConnectivity has been activated.
    // Only the last item carries the receipt, so an earlier update cannot acknowledge the batch.
    private func flushFavorites() {
        guard !pendingFavorites.isEmpty, WCSession.isSupported(),
              WCSession.default.activationState == .activated else { return }
        let ids = pendingFavorites.filter { favoriteChanges.values[$0] != nil }.sorted()
        for id in ids {
            let token = id == ids.last ? favoriteChanges.latest : nil
            guard sendToPhone(.init(action: .favorite, trackID: id, requestID: token,
                                    enabled: favoriteChanges.values[id])) else { return }
            pendingFavorites.remove(id)
        }
    }

    private func saveCatalog() {
        UserDefaults.standard.set(try? JSONEncoder().encode(favoriteChanges), forKey: "watch.favoriteChanges")
        try? JSONEncoder().encode(catalog).write(to: catalogURL, options: .atomic)
    }

    // Each transfer has two independent callbacks. Publish the JSON index only when both files are ready.
    private func installIfComplete(_ id: Int64, job: UUID) throws {
        let base = musicDirectory.appendingPathComponent("incoming-\(id)-\(job.uuidString)")
        let metadata = base.appendingPathExtension("json")
        let audio = base.appendingPathExtension("audio")
        let files = FileManager.default
        guard files.fileExists(atPath: audio.path), files.fileExists(atPath: metadata.path) else { return }
        defer { try? files.removeItem(at: metadata); try? files.removeItem(at: audio) }
        var item = try JSONDecoder().decode(WatchOfflineTrack.self, from: Data(contentsOf: metadata))
        guard item.id == id else { throw CocoaError(.fileReadCorruptFile) }
        item.audioVersion = UUID()
        let target = musicDirectory.appendingPathComponent(item.audioName)
        try files.moveItem(at: audio, to: target)
        let cover = musicDirectory.appendingPathComponent(item.artworkName)
        do {
            let player = try AVAudioPlayer(contentsOf: target)
            guard player.duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
            try item.artwork?.write(to: cover, options: .atomic)
            item.artwork = nil
            try JSONEncoder().encode(item).write(to: musicDirectory.appendingPathComponent("\(id).json"), options: .atomic)
        } catch {
            try? files.removeItem(at: cover)
            try? files.removeItem(at: target)
            throw error
        }
        let previous = offlineTracks.updateValue(item, forKey: id)
        finishDownload(id, success: true)
        rebuildQueue()
        if let previous {
            try? files.removeItem(at: musicDirectory.appendingPathComponent(previous.audioName))
            try? files.removeItem(at: musicDirectory.appendingPathComponent(previous.artworkName))
        }
    }
}

extension WatchConnectivityStore: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            isActivating = false
            guard activationState == .activated, error == nil else {
                isPhoneReachable = false
                return
            }
            updateConnection(session)
        }
    }

    nonisolated func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in self?.updateConnection(session) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in self?.updateConnection(session) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        readRecentPayload(applicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        readTransfer(message)
        readRecentPayload(message)
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        readTransfer(userInfo)
    }

    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        guard error != nil, let data = userInfoTransfer.userInfo["watchMusicCommand"] as? Data,
              let command = try? JSONDecoder().decode(WatchMusicCommand.self, from: data),
              command.action == .syncOffline else { return }
        Task { @MainActor [weak self] in
            for id in command.trackIDs where self?.downloads[id]?.requestID == command.requestID {
                self?.finishDownload(id, success: false)
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        if file.metadata?["watchCatalog"] as? Bool == true {
            guard let data = try? Data(contentsOf: file.fileURL) else { return }
            Task { @MainActor [weak self] in self?.receiveCatalog(data) }
            return
        }
        guard let rawID = file.metadata?["watchMusicTrackID"] as? String,
              let id = Int64(rawID), let token = file.metadata?["jobID"] as? String,
              let job = UUID(uuidString: token) else { return }
        let ext = file.metadata?["watchMusicMetadata"] as? Bool == true ? "json" : "audio"
        let destination = Self.musicDirectory.appendingPathComponent("incoming-\(id)-\(job.uuidString).\(ext)")
        do {
            // WCSession removes its temporary file as soon as this callback returns.
            try FileManager.default.moveItem(at: file.fileURL, to: destination)
            Task { @MainActor [weak self] in
                do { try self?.installIfComplete(id, job: job) }
                catch {
                    self?.finishDownload(id, success: false)
                    self?.message = L10n.format("ui.watch.saveFailed", error.localizedDescription)
                }
            }
        } catch {
            Task { @MainActor [weak self] in
                self?.finishDownload(id, success: false)
                self?.message = L10n.format("ui.watch.receiveFailed", error.localizedDescription)
            }
        }
    }
}

extension WatchConnectivityStore {
    private func song(_ track: WatchMusicTrack) -> WatchSong {
        let url = offlineTracks[track.id].map { musicDirectory.appendingPathComponent($0.artworkName) }
        let artists = (track.artists ?? [track.artist]).map { WatchArtist(name: $0) }
        var result = WatchSong(id: track.id, name: track.title, artists: artists,
                         album: WatchAlbum(id: track.albumID ?? track.id, name: track.album ?? "", artworkURLString: url?.absoluteString),
                         durationMS: track.durationMS ?? 0)
        result.trackNumber = track.trackNumber
        result.disc = track.disc
        return result
    }

    func removeDownload(_ id: Int64) {
        guard let item = offlineTracks[id] else { return }
        let files = FileManager.default
        do {
            try files.removeItem(at: musicDirectory.appendingPathComponent("\(id).json"))
            offlineTracks[id] = nil
            if localHistory.contains(id) {
                localHistory.removeAll { $0 == id }
                saveHistory()
            }
            rebuildQueue()
            try files.removeItem(at: musicDirectory.appendingPathComponent(item.audioName))
            try? files.removeItem(at: musicDirectory.appendingPathComponent(item.artworkName))
        } catch { message = error.localizedDescription }
    }

    func searchSongs(_ query: String) -> [WatchSong] {
        songs.filter { song in
            [song.name, song.artistText, song.album?.name ?? ""].contains { $0.localizedStandardContains(query) }
        }
    }

    var recentSongs: [WatchSong] {
        let ids = localHistory
        guard !ids.isEmpty else { return [] }
        let wanted = Set(ids)
        let available = localSongs.filter { wanted.contains($0.id) }
        let byID = Dictionary(available.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    func recordRecentlyPlayed(_ id: Int64) {
        guard offlineTracks[id] != nil, localHistory.first != id else { return }
        localHistory.removeAll { $0 == id }
        localHistory.insert(id, at: 0)
        localHistory = Array(localHistory.prefix(150))
        saveHistory()
        libraryRevision &+= 1
    }

    private func saveHistory() {
        UserDefaults.standard.set(try? JSONEncoder().encode(localHistory), forKey: Self.historyKey)
    }

    func userPlaylists() -> [WatchPlaylist] {
        let available = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var lists = catalog.playlists.filter { $0.id != 0 }.map { list in
            WatchPlaylist(id: list.id, name: list.name, tracks: list.tracks.compactMap { available[$0] })
        }
        let favorites: [Int64] = catalog.playlists.first(where: { $0.id == 0 })?.tracks ?? []
        lists.insert(WatchPlaylist(id: 0, name: L10n.string("ui.navigation.library.liked_songs"),
                                   tracks: favorites.compactMap { available[$0] }), at: 0)
        return lists
    }

    func playbackSource(for song: WatchSong) throws -> WatchPlaybackSource {
        guard let item = offlineTracks[song.id] else { throw CocoaError(.fileNoSuchFile) }
        return WatchPlaybackSource(url: musicDirectory.appendingPathComponent(item.audioName),
                                   quality: item.quality.flatMap(WatchStreamingQuality.init(rawValue:)) ?? .high)
    }

    func lyrics(id: Int64) -> [WatchLyricLine] {
        let lines = offlineTracks[id]?.lyrics
        func syllable(_ word: WatchMusicWord) -> WatchLyricSyllable {
            WatchLyricSyllable(text: word.text, startTime: word.start, endTime: word.end)
        }
        return (lines ?? []).map { line in
            let background = line.background.map { vocal in
                WatchBackgroundVocal(time: vocal.time, duration: vocal.duration, text: vocal.text,
                                     syllables: vocal.words.map(syllable), translation: vocal.translation,
                                     position: vocal.before ? .beforePrimary : .afterPrimary)
            }
            return WatchLyricLine(time: line.time, duration: line.duration, text: line.text,
                                  syllables: (line.words ?? []).map(syllable), romanization: line.romanization,
                                  romanizationSyllables: (line.romanizedWords ?? []).map(syllable),
                                  translation: line.translation, backgroundVocal: background, isSecondaryVocal: line.secondary)
        }
    }
}
