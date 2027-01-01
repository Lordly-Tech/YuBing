import AVFoundation
import Combine
import Foundation
import WatchConnectivity

@MainActor
final class WatchConnectivityStore: NSObject, ObservableObject {
    @Published private(set) var phone = WatchMusicSnapshot.empty
    @Published private(set) var onWatch = true
    @Published private(set) var isPhoneReachable = false
    @Published var message: String?
    @Published private(set) var offlineTracks: [Int64: WatchOfflineTrack] = [:]
    @Published private(set) var libraryRevision = 0
    @Published private(set) var lyricRevision = 0
    private static let historyKey = "watch.recentTrackIDs"
    private var localHistory: [Int64] = []
    private var favoriteChanges = WatchFavoriteChanges()
    private var pendingFavorites = Set<Int64>()
    private var remoteClock = WatchRemoteClock()
    private var phoneArtworkURL: URL?
    private var remoteLyrics: WatchLyricsDocument?
    private var pendingLyrics: WatchLyricsDocument?
    private(set) var catalog = WatchCatalog()
    private(set) var localSongs: [WatchSong] = []
    private(set) var phoneQueue: [WatchSong] = []
    private(set) var phoneSong: WatchSong?
    private var remoteTracks: [WatchMusicTrack] { catalog.tracks.isEmpty ? phone.tracks : catalog.tracks }
    var canSync: Bool { remoteTracks.contains { offlineTracks[$0.id] == nil } }
    var songs: [WatchSong] { onWatch ? localSongs : remoteTracks.map { song($0) } }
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
    }

    func activate() {
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            if session.activationState == .activated {
                updateConnection(session)
            } else if session.activationState == .notActivated {
                session.activate()
            }
        }
    }

    private func updateConnection(_ session: WCSession) {
        guard session.activationState == .activated else { return }
        // An old application context may still say “playing” after a cold launch.
        apply(session.receivedApplicationContext)
        let reachable = session.isReachable
        if isPhoneReachable != reachable { remoteClock.setConnected(reachable, at: Date()) }
        isPhoneReachable = reachable
        flushFavorites()
        if isPhoneReachable { sendToPhone(.init(action: .catalog)) }
    }

    func remotePosition(at date: Date) -> TimeInterval {
        remoteClock.position(of: phone, at: date)
    }

    func changeSource() {
        onWatch.toggle()
        lyricRevision &+= 1
        libraryRevision &+= 1
    }

    func missingDownloads(_ ids: [Int64]?) -> [Int64] {
        (ids ?? remoteTracks.map(\.id)).filter { offlineTracks[$0] == nil }
    }

    func requestDownloads(_ ids: [Int64]) {
        let missing = missingDownloads(ids)
        guard !missing.isEmpty else { return }
        for start in stride(from: 0, to: missing.count, by: 500) {
            let batch = Array(missing.dropFirst(start).prefix(500))
            guard sendToPhone(.init(action: .syncOffline, trackIDs: batch)) else { return }
        }
        message = L10n.string(isPhoneReachable ? "ui.watch.transfer.sent" : "ui.watch.transfer.waiting")
    }

    @discardableResult
    func sendToPhone(_ command: WatchMusicCommand) -> Bool {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              let data = try? JSONEncoder().encode(command) else {
            message = L10n.string("ui.watch.openPhone")
            return false
        }
        let session = WCSession.default
        let payload = ["watchMusicCommand": data]
        if command.action == .favorite {
            session.transferUserInfo(payload)
        } else if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { [weak self] error in
                Task { @MainActor in self?.message = error.localizedDescription }
            }
        } else if command.action == .syncOffline {
            session.transferUserInfo(payload)
        } else {
            message = L10n.string("ui.watch.unreachable")
            return false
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

    private func apply(_ context: [String: Any]) {
        guard let data = context["watchMusicSnapshot"] as? Data,
              let value = try? JSONDecoder().decode(WatchMusicSnapshot.self, from: data),
              value.updatedAt >= phone.updatedAt else { return }
        let changedSong = value.currentTrackID != phone.currentTrackID || value.lyricsToken != phone.lyricsToken
        if changedSong {
            remoteLyrics = pendingLyrics.flatMap { $0.matches(value) ? $0 : nil }
            if remoteLyrics != nil { pendingLyrics = nil }
        }
        if !onWatch, changedSong || (remoteLyrics == nil && value.lyrics != phone.lyrics) { lyricRevision &+= 1 }
        if !onWatch, value.tracks != phone.tracks || value.recentTrackIDs != phone.recentTrackIDs {
            libraryRevision &+= 1
        }
        if value.queue != phone.queue || value.currentTrackID != phone.currentTrackID ||
            value.artwork != phone.artwork || value.currentTitle != phone.currentTitle ||
            value.currentArtist != phone.currentArtist || value.duration != phone.duration {
            // Artwork views reload by URL. Editing the current song's cover keeps its track ID.
            if value.artwork != phone.artwork {
                let previous = phoneArtworkURL
                phoneArtworkURL = value.artwork.flatMap { data in
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("phone-\(UUID()).jpg")
                    do {
                        try data.write(to: url, options: .atomic)
                        return url
                    } catch { return nil }
                }
                if let previous { try? FileManager.default.removeItem(at: previous) }
            }
            let url = phoneArtworkURL
            phoneQueue = value.queue.map { song($0, artwork: $0.id == value.currentTrackID ? url : nil) }
            phoneSong = value.currentTrackID.map { id in
                phoneQueue.first { $0.id == id } ?? song(WatchMusicTrack(id: id, title: value.currentTitle,
                    artist: value.currentArtist, durationMS: Int(value.duration * 1000)), artwork: url)
            }
        }
        phone = value
    }

    private func receiveLyrics(_ document: WatchLyricsDocument) {
        if document.matches(phone) {
            remoteLyrics = document
            if !onWatch { lyricRevision &+= 1 }
        } else { pendingLyrics = document }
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
            if let error { self?.message = error.localizedDescription }
            else { self?.updateConnection(session) }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in self?.updateConnection(session) }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        Task { @MainActor [weak self] in self?.apply(applicationContext) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor [weak self] in self?.apply(message) }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        if file.metadata?["watchLyrics"] as? Bool == true {
            guard let data = try? Data(contentsOf: file.fileURL),
                  let document = try? JSONDecoder().decode(WatchLyricsDocument.self, from: data) else { return }
            Task { @MainActor [weak self] in self?.receiveLyrics(document) }
            return
        }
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
                catch { self?.message = L10n.format("ui.watch.saveFailed", error.localizedDescription) }
            }
        } catch {
            Task { @MainActor [weak self] in self?.message = L10n.format("ui.watch.receiveFailed", error.localizedDescription) }
        }
    }
}

extension WatchConnectivityStore {
    private func song(_ track: WatchMusicTrack, artwork: URL? = nil) -> WatchSong {
        let url = artwork ?? offlineTracks[track.id].map { musicDirectory.appendingPathComponent($0.artworkName) }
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
        let ids = onWatch ? localHistory : (phone.recentTrackIDs ?? [])
        guard !ids.isEmpty else { return [] }
        let wanted = Set(ids)
        let available = onWatch ? localSongs.filter { wanted.contains($0.id) }
            : remoteTracks.filter { wanted.contains($0.id) }.map { song($0) }
        let byID = Dictionary(available.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    func recordRecentlyPlayed(_ id: Int64) {
        guard onWatch, offlineTracks[id] != nil, localHistory.first != id else { return }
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
        let lines: [WatchMusicLyric]?
        if onWatch { lines = offlineTracks[id]?.lyrics }
        else if phone.currentTrackID == id { lines = remoteLyrics?.lines ?? phone.lyrics }
        else { lines = nil }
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
