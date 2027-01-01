#if os(iOS)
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
    private var publishTask: Task<Void, Never>?
    private var lastSnapshot: WatchMusicSnapshot?
    private var offlineSyncTask: Task<Void, Never>?
    private var pendingOfflineTrackIDs: [Int] = []
    private var scheduledOfflineTrackIDs = Set<Int>()
    private var transferredExports: [Int: [URL]] = [:]
    private var remainingTransfers: [Int: Int] = [:]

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
        publish(force: true)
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

    private func makeSnapshot() -> WatchMusicSnapshot {
        let tracks = library.songs.prefix(100).map {
            WatchMusicTrack(id: Int64($0.id), title: $0.name, artist: $0.artistText)
        }
        let start = max(0, min(player.currentIndex - 10, player.queue.count - 50))
        let queue = player.queue.dropFirst(start).prefix(50).map {
            WatchMusicTrack(id: Int64($0.id), title: $0.name, artist: $0.artistText)
        }
        return WatchMusicSnapshot(
            tracks: tracks,
            queue: queue,
            lyrics: player.watchLyrics,
            currentTrackID: player.currentSong.map { Int64($0.id) },
            currentTitle: player.currentSong?.name ?? "",
            currentArtist: player.currentSong?.artistText ?? "",
            isPlaying: player.isPlaying,
            progress: max(0, player.estimatedProgress()),
            duration: max(0, player.duration),
            updatedAt: Date()
        )
    }

    private func publish(force: Bool = false) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated,
              session.isPaired,
              session.isWatchAppInstalled else { return }
        let snapshot = makeSnapshot()
        if !force, let previous = lastSnapshot,
           previous.tracks == snapshot.tracks,
           previous.queue == snapshot.queue,
           previous.lyrics == snapshot.lyrics,
           previous.currentTrackID == snapshot.currentTrackID,
           previous.currentTitle == snapshot.currentTitle,
           previous.currentArtist == snapshot.currentArtist,
           previous.isPlaying == snapshot.isPlaying,
           Int(previous.progress) == Int(snapshot.progress),
           Int(previous.duration) == Int(snapshot.duration) {
            return
        }
        do {
            let data = try JSONEncoder().encode(snapshot)
            try session.updateApplicationContext(["watchMusicSnapshot": data])
            lastSnapshot = snapshot
        } catch {
            // Only mark a snapshot as delivered after WatchConnectivity accepts it.
            lastSnapshot = nil
        }
    }

    private func handle(_ command: WatchMusicCommand) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            switch command.action {
            case .play:
                guard let id = command.trackID,
                      let trackID = Int(exactly: id) else { return }
                let source = ServiceTrack.isRemote(trackID) ? self.library.network.songs(for: trackID) : self.library.localSongs
                guard let song = source.first(where: { $0.id == trackID }) else { return }
                await self.player.play(song, in: source)
            case .playFromQueue:
                guard let id = command.trackID,
                      let localID = Int(exactly: id),
                      let index = self.player.queue.firstIndex(where: { $0.id == localID }) else { return }
                await self.player.playFromQueue(at: index)
            case .toggle:
                self.player.togglePlayback()
            case .next:
                await self.player.next()
            case .previous:
                await self.player.previous()
            case .seek:
                guard let position = command.position, position.isFinite else { return }
                self.player.seek(to: max(0, position))
            case .syncOffline:
                self.startOfflineTransfer(for: command.trackIDs)
            }
            self.publish(force: true)
        }
    }

    private func updateTransferProgress() {
        for (id, parts) in progressByTrack {
            guard let job = jobIDs[id] else { continue }
            let size = parts.reduce(Int64(0)) { $0 + max($1.totalUnitCount, 0) }
            guard size > 0 else { continue }
            let sent = parts.reduce(Int64(0)) { $0 + max($1.completedUnitCount, 0) }
            library.transfers.update(job, .sending, fraction: min(1, Double(sent) / Double(size)))
        }
    }

    private func failPreparation(_ id: Int, _ message: String) {
        if let job = jobIDs.removeValue(forKey: id) { library.transfers.update(job, .failed, detail: message) }
        scheduledOfflineTrackIDs.remove(id)
    }

    private func startOfflineTransfer(for requestedTrackIDs: [Int64]) {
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
                var temporaryFiles: [URL] = []
                do {
                    let source = try await self.library.localMusic.source(for: id)
                    guard source.url.isFileURL else {
                        self.failPreparation(id, L10n.string("ui.transfer.unreadable"))
                        continue
                    }
                    let export = FileManager.default.temporaryDirectory
                        .appendingPathComponent("YuBing-Watch-\(UUID().uuidString).m4a")
                    temporaryFiles.append(export)
                    let result = await Task.detached(priority: .utility) {
                        source.url.path.withCString { input in
                            export.path.withCString { output in yb_convert_for_watch(input, output) }
                        }
                    }.value
                    let attributes = try? FileManager.default.attributesOfItem(atPath: export.path)
                    guard result >= 0,
                          (attributes?[.size] as? NSNumber)?.int64Value ?? 0 > 0 else {
                        self.failPreparation(id, L10n.string("ui.transfer.conversion_failed"))
                        temporaryFiles.forEach { try? FileManager.default.removeItem(at: $0) }
                        continue
                    }
                    let song = ServiceTrack.isRemote(id) ? self.library.network.track(for: id)?.song
                        : self.library.localSongs.first { $0.id == id }
                    guard let song else { throw ServiceError.disconnected }
                    let resolvedLyrics = try? await self.library.localMusic.localLyrics(
                        for: id, metadataTitle: song.name
                    )
                    let track = WatchMusicTrack(
                        id: Int64(id),
                        title: song.name,
                        artist: song.artistText
                    )
                    let offlineTrack = WatchOfflineTrack(
                        track: track,
                        lyrics: resolvedLyrics?.lines.map {
                            self.player.watchLyric($0, for: id)
                        } ?? []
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
        Task { @MainActor [weak self] in self?.publish(force: true) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { Task { @MainActor [weak self] in self?.publish(force: true) } }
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
        guard let rawID = fileTransfer.file.metadata?["watchMusicTrackID"] as? String,
              let id = Int(rawID), let transferID = fileTransfer.file.metadata?["jobID"] as? String,
              let job = UUID(uuidString: transferID) else { return }
        Task { @MainActor [weak self] in
            guard let self, self.jobIDs[id] == job, let remaining = self.remainingTransfers[id] else { return }
            // A failed part is terminal. A later successful part cannot undo it.
            if let error { self.library.transfers.update(job, .failed, detail: error.localizedDescription) }
            if remaining > 1 {
                self.remainingTransfers[id] = remaining - 1
                return
            }
            self.library.transfers.update(job, .completed)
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
