import AVFoundation
import Combine
import Foundation
import WatchConnectivity

@MainActor
final class WatchConnectivityStore: NSObject, ObservableObject {
    @Published private var phone = WatchMusicSnapshot.empty
    @Published private var local = WatchMusicSnapshot.empty
    @Published private(set) var onWatch = true
    @Published private(set) var isPhoneReachable = false
    @Published var message: String?
    @Published private(set) var offlineTracks: [Int64: WatchOfflineTrack] = [:]
    private var audioPlayer: AVAudioPlayer?
    private var starting = false
    private var progressTask: Task<Void, Never>?
    var snapshot: WatchMusicSnapshot { onWatch ? local : phone }
    var libraryTracks: [WatchMusicTrack] { onWatch ? local.queue : phone.tracks }
    var canSync: Bool { phone.tracks.contains { offlineTracks[$0.id] == nil } }
    var hasPhoneLibrary: Bool { isPhoneReachable || !phone.tracks.isEmpty || phone.currentTrackID != nil }

    private nonisolated static let musicDirectory: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = support.appendingPathComponent("OfflineMusic", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()
    private var musicDirectory: URL { Self.musicDirectory }

    func activate() {
        refreshDownloadedTracks()
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            if session.activationState == .activated {
                updateConnection(session)
            } else if session.activationState == .notActivated {
                session.activate()
            }
        }
        progressTask?.cancel()
        progressTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                if self.onWatch, self.local.isPlaying { self.updateLocalPlaybackState() }
            }
        }
    }

    private func updateConnection(_ session: WCSession) {
        guard session.activationState == .activated else { return }
        isPhoneReachable = session.isReachable
        apply(session.receivedApplicationContext)
    }

    func changeSource() {
        if onWatch {
            starting = false
            audioPlayer?.pause()
            updateLocalPlaybackState()
        }
        onWatch.toggle()
    }

    func send(_ command: WatchMusicCommand) {
        if command.action == .syncOffline {
            let missing = phone.tracks.map(\.id).filter { offlineTracks[$0] == nil }
            guard !missing.isEmpty else { return }
            if sendToPhone(.init(action: .syncOffline, trackIDs: missing)) {
                message = isPhoneReachable ? "已请求同步" : "等待连接 iPhone"
            }
            return
        }
        guard onWatch else { sendToPhone(command); return }
        switch command.action {
        case .play, .playFromQueue:
            if let id = command.trackID { playLocally(id) }
        case .toggle:
            if starting { return }
            guard let player = audioPlayer else {
                if let id = local.queue.first?.id { playLocally(id) }
                return
            }
            if player.isPlaying {
                player.pause()
                updateLocalPlaybackState()
            } else {
                if local.progress >= player.duration { player.currentTime = 0 }
                start(player)
            }
        case .seek:
            if let player = audioPlayer, let time = command.position, time.isFinite {
                player.currentTime = min(max(time, 0), player.duration)
                updateLocalPlaybackState()
            }
        case .next: advance(by: 1)
        case .previous: advance(by: -1)
        case .syncOffline: break
        }
    }

    @discardableResult
    private func sendToPhone(_ command: WatchMusicCommand) -> Bool {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              let data = try? JSONEncoder().encode(command) else {
            message = "请在 iPhone 上打开鱼饼。"
            return false
        }
        let session = WCSession.default
        let payload = ["watchMusicCommand": data]
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { [weak self] error in
                Task { @MainActor in self?.message = error.localizedDescription }
            }
        } else if command.action == .syncOffline {
            session.transferUserInfo(payload)
        } else {
            message = "iPhone 未连接"
            return false
        }
        return true
    }

    private func playLocally(_ id: Int64) {
        guard let item = offlineTracks[id] else { return }
        do {
            let player = try AVAudioPlayer(contentsOf: musicDirectory.appendingPathComponent(item.audioName))
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
            player.delegate = self
            audioPlayer?.stop()
            audioPlayer = player
            local = WatchMusicSnapshot(queue: local.queue, lyrics: item.lyrics, currentTrackID: id,
                                       currentTitle: item.track.title, currentArtist: item.track.artist,
                                       duration: player.duration, updatedAt: Date())
            start(player)
        } catch {
            message = "播放失败：\(error.localizedDescription)"
        }
    }

    private func start(_ player: AVAudioPlayer) {
        starting = true
        AVAudioSession.sharedInstance().activate(options: []) { [weak self] activated, error in
            Task { @MainActor in
                guard let self, self.starting, self.onWatch, self.audioPlayer === player else { return }
                self.starting = false
                guard activated, player.play() else {
                    self.clearPlayer(error)
                    return
                }
                self.updateLocalPlaybackState()
            }
        }
    }

    private func clearPlayer(_ error: Error?) {
        starting = false
        audioPlayer?.stop()
        audioPlayer = nil
        local = WatchMusicSnapshot(queue: local.queue)
        message = error?.localizedDescription ?? "无法在手表播放这首歌曲。"
    }

    func canAdvance(by offset: Int) -> Bool {
        guard let index = snapshot.queue.firstIndex(where: { $0.id == snapshot.currentTrackID }) else { return false }
        return snapshot.queue.indices.contains(index + offset)
    }

    private func advance(by offset: Int) {
        guard let index = local.queue.firstIndex(where: { $0.id == local.currentTrackID }),
              local.queue.indices.contains(index + offset) else { return }
        playLocally(local.queue[index + offset].id)
    }

    private func updateLocalPlaybackState() {
        guard let audioPlayer else { return }
        local.isPlaying = audioPlayer.isPlaying
        local.progress = audioPlayer.currentTime
        local.updatedAt = Date()
    }

    private func refreshDownloadedTracks() {
        let files = (try? FileManager.default.contentsOfDirectory(at: musicDirectory, includingPropertiesForKeys: nil)) ?? []
        var tracks: [Int64: WatchOfflineTrack] = [:]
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
        local.queue = offlineTracks.values.map(\.track).sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    private func apply(_ context: [String: Any]) {
        guard let data = context["watchMusicSnapshot"] as? Data,
              let value = try? JSONDecoder().decode(WatchMusicSnapshot.self, from: data),
              value.updatedAt >= phone.updatedAt else { return }
        if offlineTracks.isEmpty && phone == .empty && !value.tracks.isEmpty { onWatch = false }
        phone = value
    }

    // Each transfer has two independent callbacks. Publish the JSON index only when both files are ready.
    private func installIfComplete(_ id: Int64, job: UUID) throws {
        let base = musicDirectory.appendingPathComponent("incoming-\(id)-\(job.uuidString)")
        let metadata = base.appendingPathExtension("json")
        let audio = base.appendingPathExtension("m4a")
        let files = FileManager.default
        guard files.fileExists(atPath: audio.path), files.fileExists(atPath: metadata.path) else { return }
        defer { try? files.removeItem(at: metadata); try? files.removeItem(at: audio) }
        var item = try JSONDecoder().decode(WatchOfflineTrack.self, from: Data(contentsOf: metadata))
        guard item.id == id, try AVAudioPlayer(contentsOf: audio).duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
        item.audioVersion = UUID()
        let target = musicDirectory.appendingPathComponent(item.audioName)
        try files.moveItem(at: audio, to: target)
        do {
            try JSONEncoder().encode(item).write(to: musicDirectory.appendingPathComponent("\(id).json"), options: .atomic)
        } catch {
            try? files.removeItem(at: target)
            throw error
        }
        let previous = offlineTracks.updateValue(item, forKey: id)
        rebuildQueue()
        if let previous { try? files.removeItem(at: musicDirectory.appendingPathComponent(previous.audioName)) }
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
        guard let rawID = file.metadata?["watchMusicTrackID"] as? String,
              let id = Int64(rawID), let token = file.metadata?["jobID"] as? String,
              let job = UUID(uuidString: token) else { return }
        let ext = file.metadata?["watchMusicMetadata"] as? Bool == true ? "json" : "m4a"
        let destination = Self.musicDirectory.appendingPathComponent("incoming-\(id)-\(job.uuidString).\(ext)")
        do {
            // WCSession removes its temporary file as soon as this callback returns.
            try FileManager.default.moveItem(at: file.fileURL, to: destination)
            Task { @MainActor [weak self] in
                do { try self?.installIfComplete(id, job: job) }
                catch { self?.message = "保存失败：\(error.localizedDescription)" }
            }
        } catch {
            Task { @MainActor [weak self] in self?.message = "接收失败：\(error.localizedDescription)" }
        }
    }
}

extension WatchConnectivityStore: AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard player === audioPlayer else { return }
        guard flag else { clearPlayer(nil); return }
        local.isPlaying = false
        local.progress = local.duration
        if onWatch { advance(by: 1) }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        if player === audioPlayer { clearPlayer(error) }
    }
}
