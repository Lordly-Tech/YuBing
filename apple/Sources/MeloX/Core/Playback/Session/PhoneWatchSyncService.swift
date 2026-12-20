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
    private(set) var offlineSyncMessage: String?
    private var offlineSyncHadError = false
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
        let queue = player.queue.prefix(50).map {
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
            progress: max(0, player.progress),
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
        lastSnapshot = snapshot
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? session.updateApplicationContext(["watchMusicSnapshot": data])
    }

    private func handle(_ command: WatchMusicCommand) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            switch command.action {
            case .play:
                guard let id = command.trackID,
                      let localID = Int(exactly: id),
                      let song = self.library.songs.first(where: { $0.id == localID }) else { return }
                await self.player.play(song, in: self.library.songs)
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

    private func startOfflineTransfer(for requestedTrackIDs: [Int64]) {
        let session = WCSession.default
        guard session.activationState == .activated,
              session.isPaired,
              session.isWatchAppInstalled else {
            offlineSyncMessage = "请先配对 Apple Watch 并安装鱼饼手表端。"
            return
        }
        let trackIDs = requestedTrackIDs.compactMap { Int(exactly: $0) }
        guard !trackIDs.isEmpty else { return }
        if offlineSyncTask == nil, remainingTransfers.isEmpty {
            offlineSyncHadError = false
        }
        offlineSyncMessage = "正在准备歌曲并传送到 Apple Watch。"
        let newTrackIDs = trackIDs.filter {
            !scheduledOfflineTrackIDs.contains($0)
        }
        pendingOfflineTrackIDs.append(contentsOf: newTrackIDs)
        scheduledOfflineTrackIDs.formUnion(newTrackIDs)
        guard offlineSyncTask == nil else { return }
        offlineSyncTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled, !self.pendingOfflineTrackIDs.isEmpty {
                while !Task.isCancelled, self.remainingTransfers.count >= 2 {
                    try? await Task.sleep(for: .seconds(1))
                }
                guard !Task.isCancelled else { break }
                let id = self.pendingOfflineTrackIDs.removeFirst()
                var temporaryFiles: [URL] = []
                do {
                    let source = try await self.library.localMusic.source(for: id)
                    guard source.url.isFileURL else {
                        self.offlineSyncHadError = true
                        self.offlineSyncMessage = "无法读取所选歌曲的本地音频文件。"
                        self.scheduledOfflineTrackIDs.remove(id)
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
                        self.offlineSyncHadError = true
                        self.offlineSyncMessage = "无法为 Apple Watch 转换这首歌曲。"
                        temporaryFiles.forEach { try? FileManager.default.removeItem(at: $0) }
                        self.scheduledOfflineTrackIDs.remove(id)
                        continue
                    }
                    let song = self.library.songs.first { $0.id == id }
                    let resolvedLyrics = try? await self.library.localMusic.localLyrics(
                        for: id, metadataTitle: song?.name
                    )
                    let track = WatchMusicTrack(
                        id: Int64(id),
                        title: song?.name ?? source.url.deletingPathExtension().lastPathComponent,
                        artist: song?.artistText ?? ""
                    )
                    let offlineTrack = WatchOfflineTrack(
                        track: track,
                        lyrics: resolvedLyrics?.lines.map {
                            WatchMusicLyric(
                                id: $0.id,
                                time: $0.time,
                                text: $0.text,
                                translation: $0.translation
                            )
                        } ?? []
                    )
                    let metadata = FileManager.default.temporaryDirectory
                        .appendingPathComponent("YuBing-Watch-\(UUID().uuidString).json")
                    temporaryFiles.append(metadata)
                    try JSONEncoder().encode(offlineTrack).write(to: metadata, options: .atomic)
                    self.transferredExports[id] = temporaryFiles
                    self.remainingTransfers[id] = 2
                    session.transferFile(export, metadata: ["watchMusicTrackID": String(id)])
                    session.transferFile(metadata, metadata: [
                        "watchMusicTrackID": String(id),
                        "watchMusicMetadata": true
                    ])
                } catch {
                    self.offlineSyncHadError = true
                    self.offlineSyncMessage = "准备手表离线歌曲失败：\(error.localizedDescription)"
                    temporaryFiles.forEach { try? FileManager.default.removeItem(at: $0) }
                    self.scheduledOfflineTrackIDs.remove(id)
                    continue
                }
            }
            self.offlineSyncTask = nil
            if self.pendingOfflineTrackIDs.isEmpty,
               self.remainingTransfers.isEmpty,
               !self.offlineSyncHadError {
                self.offlineSyncMessage = "所选歌曲已传送到 Apple Watch。"
            }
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
              let id = Int(rawID) else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let error {
                self.offlineSyncHadError = true
                self.offlineSyncMessage = "传送歌曲失败：\(error.localizedDescription)"
            }
            let remaining = self.remainingTransfers[id, default: 1] - 1
            if remaining <= 0 {
                self.remainingTransfers[id] = nil
                self.scheduledOfflineTrackIDs.remove(id)
                if let exports = self.transferredExports.removeValue(forKey: id) {
                    exports.forEach { try? FileManager.default.removeItem(at: $0) }
                }
                if self.offlineSyncTask == nil,
                   self.pendingOfflineTrackIDs.isEmpty,
                   self.remainingTransfers.isEmpty {
                    if !self.offlineSyncHadError {
                        self.offlineSyncMessage = "所选歌曲已传送到 Apple Watch。"
                    }
                }
            } else {
                self.remainingTransfers[id] = remaining
            }
        }
    }
}
#endif
