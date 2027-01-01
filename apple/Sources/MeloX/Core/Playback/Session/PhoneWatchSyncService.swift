#if os(iOS)
import AVFoundation
import Foundation
import Observation
import WatchConnectivity
import YBAudio

@MainActor
@Observable
final class PhoneWatchSyncService: NSObject {
    private let library: LibraryStore
    private let player: PlayerStore
    private var jobIDs: [Int: UUID] = [:]
    private var progressByTrack: [Int: [Progress]] = [:]
    private var watchRequests: [Int: UUID] = [:]
    private var lastReported: [Int: Int] = [:]
    private var failedTransfers = Set<Int>()
    private var publishTask: Task<Void, Never>?
    private var offlineSyncTask: Task<Void, Never>?
    private var pendingOfflineTrackIDs: [Int] = []
    private var scheduledOfflineTrackIDs = Set<Int>()
    private var transferredExports: [Int: [URL]] = [:]
    private var remainingTransfers: [Int: Int] = [:]

    private var lastCatalog: WatchCatalog?
    private var catalogDirty = true
    private var favoriteReceipt: UUID? = UserDefaults.standard.string(forKey: "watch.favoriteReceipt").flatMap(UUID.init(uuidString:))
    private var observingCatalog = false
    private var catalogInFlight: URL?
    private var recentTask: Task<Void, Never>?
    private var lastHistory: [Int]?
    private var recentRetryAt: Date?
    private var recentSongs: [Song]?
    private var recentCovers: [URL: Data] = [:]
    init(library: LibraryStore, player: PlayerStore) {
        self.library = library
        self.player = player
        super.init()
    }

    func start() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        publish()
        publishTask?.cancel()
        publishTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.publish()
                self?.updateTransferProgress()
            }
        }
    }

    func syncOffline(trackIDs: [Int]) {
        startOfflineTransfer(for: trackIDs.map(Int64.init))
    }

    private func watchTrack(_ song: Song) -> WatchMusicTrack {
        WatchMusicTrack(id: Int64(song.id), title: song.name, artist: song.artistText,
                        album: song.album?.name, durationMS: song.durationMS, trackNumber: song.trackNumber,
                        albumID: Int64(song.shelfAlbumID), disc: song.disc.flatMap(Int.init),
                        artists: song.artists.count > 1 ? song.artists.map(\.name) : nil)
    }

    private func publishCatalog(_ session: WCSession) {
        guard catalogDirty, catalogInFlight == nil else { return }
        func readLibrary() -> WatchCatalog {
            var playlists = library.userPlaylists.map { list in
                WatchMusicPlaylist(id: Int64(list.id), name: list.name,
                                   tracks: list.trackIDs.map { Int64($0.id) })
            }
            // Downloads from other sources remain available when the phone changes libraries.
            let favorites = library.allSongs.filter { library.contains(song: $0) }.map { Int64($0.id) }
            playlists.insert(WatchMusicPlaylist(id: 0, name: L10n.string("ui.navigation.library.liked_songs"),
                                                tracks: favorites), at: 0)
            return WatchCatalog(tracks: library.songs.map(watchTrack), playlists: playlists,
                                favoriteReceipt: favoriteReceipt)
        }
        var next: WatchCatalog
        if observingCatalog {
            next = readLibrary()
        } else {
            observingCatalog = true
            next = withObservationTracking { readLibrary() } onChange: { [weak self] in
                Task { @MainActor in
                    self?.observingCatalog = false
                    self?.catalogDirty = true
                }
            }
        }
        catalogDirty = false
        publishRecent()
        guard lastCatalog != next else { return }
        lastCatalog = next
        next.updatedAt = Date()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("YuBing-Catalog-\(UUID()).json")
        do {
            try JSONEncoder().encode(next).write(to: url, options: .atomic)
            catalogInFlight = url
            session.transferFile(url, metadata: ["watchCatalog": true])
        } catch {
            lastCatalog = nil
            catalogDirty = true
        }
    }

    nonisolated static func resolveRecent(_ history: [Int], from songs: [Song]) -> [Song] {
        var wanted = Set(history)
        guard !wanted.isEmpty else { return [] }
        var byID: [Int: Song] = [:]
        for song in songs where wanted.remove(song.id) != nil {
            byID[song.id] = song
            if wanted.isEmpty { break }
        }
        var result: [Song] = []
        for id in history {
            if let song = byID.removeValue(forKey: id) { result.append(song) }
            if result.count == WatchRecentTrack.limit { break }
        }
        return result
    }

    private func publishRecent(requested: Bool = false) {
        let history = library.recentTrackIDs
        lastHistory = history
        let songs = Self.resolveRecent(history, from: library.allSongs)
        guard requested || recentSongs != songs else { return }
        recentRetryAt = nil
        recentSongs = songs
        recentTask?.cancel()
        let urls = Set(songs.compactMap { $0.album?.artworkURL })
        recentCovers = recentCovers.filter { urls.contains($0.key) }
        recentTask = Task { [weak self] in
            guard let self else { return }
            // Make the list usable before a music server has returned any missing covers.
            for url in urls where recentCovers[url] == nil && FileManager.default.fileExists(atPath: url.path) {
                let image = await Self.thumbnail(url, byteLimit: 1_400, pixels: 68)
                guard !Task.isCancelled else { return }
                recentCovers[url] = image
            }
            guard !Task.isCancelled else { return }
            sendRecent(songs, immediate: requested)
            guard requested else { return }
            var changed = false
            for url in urls where recentCovers[url] == nil {
                let image = await Self.thumbnail(url, byteLimit: 1_400, pixels: 68)
                guard !Task.isCancelled else { return }
                if let image { recentCovers[url] = image; changed = true }
            }
            if changed { sendRecent(songs, immediate: true) }
        }
    }

    private func sendRecent(_ songs: [Song], immediate: Bool) {
        let tracks = songs.map { song in
            WatchRecentTrack(id: Int64(song.id), title: song.name, artist: song.artistText,
                             artwork: (song.album?.artworkURL).flatMap { recentCovers[$0] })
        }
        do {
            let data = try WatchRecentTrack.encodePreview(tracks)
            let session = WCSession.default
            let payload: [String: Any] = [WatchRecentTrack.contextKey: data,
                                          WatchRecentTrack.dateKey: Date().timeIntervalSince1970]
            if immediate && session.isReachable {
                session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
            }
            try session.updateApplicationContext(payload)
        } catch {
            recentSongs = nil
            recentRetryAt = Date().addingTimeInterval(30)
        }
    }

    nonisolated private static func thumbnail(_ url: URL?, byteLimit: Int, pixels: Int = 400) async -> Data? {
        guard let url, let source = try? await ArtworkDataLoader.data(from: url, preferredPixelSize: pixels) else { return nil }
        return await Task.detached(priority: .utility) {
            ArtworkThumbnailEncoder.jpegData(from: source, maximumPixelSize: pixels, maximumByteCount: byteLimit)
        }.value
    }

    private func publish() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated,
              session.isPaired,
              session.isWatchAppInstalled else { return }
        publishCatalog(session)
        if lastHistory != library.recentTrackIDs { publishRecent() }
        if let retry = recentRetryAt, retry <= Date() { publishRecent() }
    }

    private func handle(_ command: WatchMusicCommand) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            switch command.action {
            case .favorite:
                guard let id = command.trackID, let enabled = command.enabled,
                      let song = library.allSongs.first(where: { Int64($0.id) == id }) else { return }
                library.setSongLiked(song, isLiked: enabled)
                if let token = command.requestID {
                    favoriteReceipt = token
                    UserDefaults.standard.set(token.uuidString, forKey: "watch.favoriteReceipt")
                }
                catalogDirty = true
            case .catalog:
                if catalogInFlight == nil { lastCatalog = nil; catalogDirty = true }
            case .recent:
                publishRecent(requested: true)
            case .syncOffline:
                self.startOfflineTransfer(for: command.trackIDs, requestID: command.requestID)
            }
            self.publish()
        }
    }

    private func report(_ id: Int, _ phase: WatchTransferUpdate.Phase, fraction: Double = 0) {
        guard let token = watchRequests[id], WCSession.isSupported(),
              WCSession.default.activationState == .activated else { return }
        let session = WCSession.default
        let update = WatchTransferUpdate(requestID: token, id: Int64(id), phase: phase, fraction: fraction)
        guard let data = try? JSONEncoder().encode(update) else { return }
        let payload = [WatchTransferUpdate.key: data]
        if phase == .failed { session.transferUserInfo(payload) }
        guard session.isReachable else {
            lastReported[id] = nil
            return
        }
        if phase == .sending {
            let percent = Int(fraction * 100)
            guard lastReported[id] != percent else { return }
            lastReported[id] = percent
        }
        session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
    }

    private func updateTransferProgress() {
        for (id, parts) in progressByTrack {
            guard let job = jobIDs[id], !failedTransfers.contains(id) else { continue }
            let size = parts.reduce(Int64(0)) { $0 + max($1.totalUnitCount, 0) }
            guard size > 0 else { continue }
            let sent = parts.reduce(Int64(0)) { $0 + max($1.completedUnitCount, 0) }
            let fraction = min(1, Double(sent) / Double(size))
            library.transfers.update(job, .sending, fraction: fraction)
            report(id, .sending, fraction: fraction)
        }
    }

    private func failPreparation(_ id: Int, _ message: String) {
        report(id, .failed)
        watchRequests[id] = nil
        if let job = jobIDs.removeValue(forKey: id) { library.transfers.update(job, .failed, detail: message) }
        scheduledOfflineTrackIDs.remove(id)
    }

    nonisolated static func prepareAudio(_ source: PlaybackSource) async throws -> (URL, String) {
        try await Task.detached(priority: .utility) {
            defer { withExtendedLifetime(source.folderAccess) {} }
            let files = FileManager.default
            let ext = source.format?.lowercased() ?? ""
            let base = files.temporaryDirectory.appendingPathComponent("YuBing-Watch-\(UUID())")
            // A decoded Ogg cache also ends in .flac. Check the original container AND the codec.
            if WatchOfflineTrack.originals.contains(ext),
               let info = LocalAudioDecoder.audioInfo(source.url), info.isLossless == true,
               let probe = try? AVAudioPlayer(contentsOf: source.url), probe.duration > 0 {
                let target = base.appendingPathExtension(ext)
                try files.copyItem(at: source.url, to: target)
                return (target, info.isHiRes ? "hiResolution" : "lossless")
            }
            let target = base.appendingPathExtension("m4a")
            let result = source.url.path.withCString { input in
                target.path.withCString { output in yb_convert_for_watch(input, output) }
            }
            guard result >= 0, let probe = try? AVAudioPlayer(contentsOf: target), probe.duration > 0 else {
                try? files.removeItem(at: target)
                throw CocoaError(.fileReadCorruptFile)
            }
            return (target, "high")
        }.value
    }

    private func startOfflineTransfer(for requestedTrackIDs: [Int64], requestID: UUID? = nil) {
        if let requestID {
            for rawID in requestedTrackIDs {
                guard let id = Int(exactly: rawID) else { continue }
                watchRequests[id] = requestID
                lastReported[id] = nil
            }
        }
        let newTrackIDs = requestedTrackIDs.compactMap { Int(exactly: $0) }.filter {
            scheduledOfflineTrackIDs.insert($0).inserted
        }
        guard !newTrackIDs.isEmpty else { return }
        let ids = Set(newTrackIDs)
        let titles = Dictionary(library.allSongs.lazy.filter { ids.contains($0.id) }.map { ($0.id, $0.name) },
                                uniquingKeysWith: { first, _ in first })
        let jobs = library.transfers.enqueue(.watch, newTrackIDs.map { titles[$0] ?? String($0) })
        for (id, job) in zip(newTrackIDs, jobs) { jobIDs[id] = job }
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else {
            let reason = L10n.string("ui.transfer.watch_unavailable")
            for id in newTrackIDs { failPreparation(id, reason) }
            return
        }
        let session = WCSession.default
        pendingOfflineTrackIDs.append(contentsOf: newTrackIDs)
        guard offlineSyncTask == nil else { return }
        offlineSyncTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled, !self.pendingOfflineTrackIDs.isEmpty {
                while !Task.isCancelled, self.remainingTransfers.count >= 2 {
                    try? await Task.sleep(for: .seconds(1))
                }
                guard !Task.isCancelled else { break }
                let id = self.pendingOfflineTrackIDs.removeFirst()
                guard let job = self.jobIDs[id] else { continue }
                self.library.transfers.update(job, .preparing)
                self.report(id, .preparing)
                var temporaryFiles: [URL] = []
                do {
                    let source = try await self.library.localMusic.source(for: id)
                    guard source.url.isFileURL else {
                        self.failPreparation(id, L10n.string("ui.transfer.unreadable"))
                        continue
                    }
                    let (export, quality) = try await Self.prepareAudio(source)
                    temporaryFiles.append(export)
                    let song = ServiceTrack.isRemote(id) ? self.library.network.track(for: id)?.song
                        : self.library.localSongs.first { $0.id == id }
                    guard let song else { throw ServiceError.disconnected }
                    let resolvedLyrics = try? await self.library.localMusic.localLyrics(
                        for: id, metadataTitle: song.name
                    )
                    let cover = await Self.thumbnail(song.album?.artworkURL, byteLimit: 120_000)
                    let offlineTrack = WatchOfflineTrack(
                        track: self.watchTrack(song),
                        lyrics: resolvedLyrics?.lines.map { self.player.watchLyric($0, for: id) } ?? [],
                        audioExtension: export.pathExtension, quality: quality, artwork: cover
                    )
                    let metadata = FileManager.default.temporaryDirectory
                        .appendingPathComponent("YuBing-Watch-\(UUID().uuidString).json")
                    temporaryFiles.append(metadata)
                    try JSONEncoder().encode(offlineTrack).write(to: metadata, options: .atomic)
                    self.transferredExports[id] = temporaryFiles
                    self.remainingTransfers[id] = 2
                    let audio = session.transferFile(export, metadata: ["watchMusicTrackID": String(id), "jobID": job.uuidString])
                    let info = session.transferFile(metadata, metadata: [
                        "watchMusicTrackID": String(id), "jobID": job.uuidString,
                        "watchMusicMetadata": true
                    ])
                    self.progressByTrack[id] = [audio.progress, info.progress]
                    self.library.transfers.update(job, .sending)
                    self.report(id, .sending)
                } catch {
                    self.failPreparation(id, error.localizedDescription)
                    temporaryFiles.forEach { try? FileManager.default.removeItem(at: $0) }
                }
            }
            self.offlineSyncTask = nil
        }
    }
}

extension PhoneWatchSyncService: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor [weak self] in self?.publish() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { Task { @MainActor [weak self] in self?.publish() } }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let data = message["watchMusicCommand"] as? Data,
              let command = try? JSONDecoder().decode(WatchMusicCommand.self, from: data) else { return }
        Task { @MainActor [weak self] in self?.handle(command) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo["watchMusicCommand"] as? Data,
              let command = try? JSONDecoder().decode(WatchMusicCommand.self, from: data) else { return }
        Task { @MainActor [weak self] in self?.handle(command) }
    }

    nonisolated func session(
        _ session: WCSession,
        didFinish fileTransfer: WCSessionFileTransfer,
        error: Error?
    ) {
        // Clean up any standalone lyric transfer queued before upgrading.
        if fileTransfer.file.metadata?["watchLyrics"] as? Bool == true {
            let url = fileTransfer.file.fileURL
            try? FileManager.default.removeItem(at: url)
            return
        }
        if fileTransfer.file.metadata?["watchCatalog"] as? Bool == true {
            let url = fileTransfer.file.fileURL
            try? FileManager.default.removeItem(at: url)
            Task { @MainActor [weak self] in
                guard let self, catalogInFlight == url else { return }
                catalogInFlight = nil
                if error != nil { lastCatalog = nil; catalogDirty = true }
            }
            return
        }
        guard let rawID = fileTransfer.file.metadata?["watchMusicTrackID"] as? String,
              let id = Int(rawID), let transferID = fileTransfer.file.metadata?["jobID"] as? String,
              let job = UUID(uuidString: transferID) else { return }
        Task { @MainActor [weak self] in
            guard let self, self.jobIDs[id] == job, let remaining = self.remainingTransfers[id] else { return }
            // A failed part is terminal. A later successful part cannot undo it.
            if let error {
                self.failedTransfers.insert(id)
                self.library.transfers.update(job, .failed, detail: error.localizedDescription)
            }
            if remaining > 1 {
                self.remainingTransfers[id] = remaining - 1
                return
            }
            if self.failedTransfers.remove(id) != nil {
                self.report(id, .failed)
            } else {
                self.library.transfers.update(job, .completed)
                self.report(id, .saving)
            }
            self.watchRequests[id] = nil
            self.lastReported[id] = nil
            self.jobIDs[id] = nil
            self.progressByTrack[id] = nil
            self.remainingTransfers[id] = nil
            self.scheduledOfflineTrackIDs.remove(id)
            if let exports = self.transferredExports.removeValue(forKey: id) {
                exports.forEach { try? FileManager.default.removeItem(at: $0) }
            }
        }
    }
}
#endif
