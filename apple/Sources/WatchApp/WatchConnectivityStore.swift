import AVFoundation
import Combine
import Foundation
import WatchConnectivity

@MainActor
final class WatchConnectivityStore: NSObject, ObservableObject {
    @Published private(set) var snapshot = WatchMusicSnapshot.empty
    @Published private(set) var isPhoneReachable = false
    @Published private(set) var message: String?
    @Published private(set) var downloadedIDs = Set<Int64>()
    @Published private(set) var offlineTracks: [Int64: WatchOfflineTrack] = [:]

    private var audioPlayer: AVAudioPlayer?
    private var localPlaybackID: Int64?
    private var progressTask: Task<Void, Never>?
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
        guard WCSession.isSupported() else {
            message = "此 Apple Watch 不支持与 iPhone 连接。"
            return
        }
        let session = WCSession.default
        session.delegate = self
        isPhoneReachable = session.isReachable
        apply(session.receivedApplicationContext)
        if session.activationState == .notActivated {
            session.activate()
        }
        progressTask?.cancel()
        progressTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.updateLocalPlaybackState()
            }
        }
    }

    func send(_ command: WatchMusicCommand) {
        if command.action == .syncOffline {
            let missing = snapshot.tracks.map(\.id).filter { !downloadedIDs.contains($0) }
            guard !missing.isEmpty else {
                message = "已显示的歌曲都已同步到手表。"
                return
            }
            sendToPhone(.init(action: .syncOffline, trackIDs: missing), queueWhenUnreachable: true)
            message = "正在把显示的歌曲同步到手表。"
            return
        }

        if let id = command.trackID, command.action == .play, downloadedIDs.contains(id) {
            playLocally(id)
            return
        }
        if command.action == .playFromQueue,
           let id = command.trackID, downloadedIDs.contains(id) {
            playLocally(id)
            return
        }
        if localPlaybackID != nil {
            switch command.action {
            case .toggle:
                if audioPlayer?.isPlaying == true { audioPlayer?.pause() }
                else { audioPlayer?.play() }
                updateLocalPlaybackState()
                return
            case .seek:
                if let position = command.position, position.isFinite {
                    audioPlayer?.currentTime = min(max(position, 0), audioPlayer?.duration ?? 0)
                    updateLocalPlaybackState()
                }
                return
            case .next:
                playNextOfflineTrack(by: 1)
                return
            case .previous:
                playNextOfflineTrack(by: -1)
                return
            default:
                break
            }
        }
        if localPlaybackID != nil {
            guard WCSession.default.activationState == .activated,
                  WCSession.default.isReachable else {
                message = "请连接 iPhone 后再切换到手机曲库。"
                return
            }
            audioPlayer?.stop()
            audioPlayer = nil
            localPlaybackID = nil
        }
        sendToPhone(command, queueWhenUnreachable: false)
    }

    private func sendToPhone(_ command: WatchMusicCommand, queueWhenUnreachable: Bool) {
        let session = WCSession.default
        guard session.activationState == .activated else {
            message = "请先打开 iPhone 上的鱼饼同步曲库。"
            return
        }
        guard let data = try? JSONEncoder().encode(command) else { return }
        let payload = ["watchMusicCommand": data]
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { [weak self] error in
                Task { @MainActor in self?.message = error.localizedDescription }
            }
        } else if queueWhenUnreachable {
            session.transferUserInfo(payload)
        } else {
            message = "请连接 iPhone，或先把歌曲同步到手表。"
        }
    }

    private func playLocally(_ id: Int64) {
        guard let track = offlineTracks[id]?.track ?? snapshot.tracks.first(where: { $0.id == id }),
              let file = audioFile(for: id) else { return }
        do {
            audioPlayer?.stop()
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playback, mode: .default, policy: .longFormAudio)
            let player = try AVAudioPlayer(contentsOf: file)
            player.delegate = self
            player.prepareToPlay()
            audioPlayer = player
            localPlaybackID = id
            snapshot.currentTrackID = id
            snapshot.currentTitle = track.title
            snapshot.currentArtist = track.artist
            snapshot.isPlaying = false
            snapshot.progress = 0
            snapshot.duration = player.duration
            snapshot.updatedAt = Date()
            message = nil
            audioSession.activate(options: []) { [weak self] activated, error in
                Task { @MainActor in
                    guard self?.audioPlayer === player else { return }
                    guard activated, player.play() else {
                        self?.message = error?.localizedDescription ?? "无法启动手表音频播放。"
                        return
                    }
                    self?.updateLocalPlaybackState()
                }
            }
        } catch {
            message = "手表无法播放这首文件：\(error.localizedDescription)"
        }
    }

    private func playNextOfflineTrack(by offset: Int) {
        let ids = libraryTracks.map(\.id).filter { downloadedIDs.contains($0) }
        guard let current = localPlaybackID,
              let index = ids.firstIndex(of: current),
              ids.indices.contains(index + offset) else {
            message = "手表里没有更多已下载的歌曲。"
            return
        }
        playLocally(ids[index + offset])
    }

    private func updateLocalPlaybackState() {
        guard localPlaybackID != nil, let audioPlayer else { return }
        snapshot.isPlaying = audioPlayer.isPlaying
        snapshot.progress = audioPlayer.currentTime
        snapshot.duration = audioPlayer.duration
        snapshot.updatedAt = Date()
    }

    private func audioFile(for id: Int64) -> URL? {
        (try? FileManager.default.contentsOfDirectory(
            at: musicDirectory, includingPropertiesForKeys: nil
        ))?.first {
            $0.deletingPathExtension().lastPathComponent == String(id)
                && $0.pathExtension.lowercased() == "m4a"
        }
    }

    private func refreshDownloadedTracks() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: musicDirectory, includingPropertiesForKeys: nil
        )) ?? []
        let audioIDs = Set(files.filter { $0.pathExtension.lowercased() == "m4a" }
            .compactMap { Int64($0.deletingPathExtension().lastPathComponent) })
        let metadata = Dictionary(uniqueKeysWithValues: files
            .filter { $0.pathExtension.lowercased() == "json" }
            .compactMap { url -> (Int64, WatchOfflineTrack)? in
                guard let id = Int64(url.deletingPathExtension().lastPathComponent),
                      let data = try? Data(contentsOf: url),
                      let track = try? JSONDecoder().decode(WatchOfflineTrack.self, from: data),
                      track.id == id else { return nil }
                return (id, track)
            })
        offlineTracks = metadata
        downloadedIDs = audioIDs.intersection(Set(metadata.keys))
    }

    var libraryTracks: [WatchMusicTrack] {
        var tracks = snapshot.tracks
        for offline in offlineTracks.values where !tracks.contains(where: { $0.id == offline.id }) {
            tracks.append(offline.track)
        }
        return tracks.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    var currentLyrics: [WatchMusicLyric] {
        if let id = localPlaybackID, let lyrics = offlineTracks[id]?.lyrics { return lyrics }
        return snapshot.lyrics
    }

    private func apply(_ context: [String: Any]) {
        guard let data = context["watchMusicSnapshot"] as? Data,
              let value = try? JSONDecoder().decode(WatchMusicSnapshot.self, from: data) else { return }
        let previous = snapshot
        snapshot = value
        if localPlaybackID != nil {
            snapshot.currentTrackID = previous.currentTrackID
            snapshot.currentTitle = previous.currentTitle
            snapshot.currentArtist = previous.currentArtist
            snapshot.lyrics = offlineTracks[previous.currentTrackID ?? -1]?.lyrics ?? previous.lyrics
            updateLocalPlaybackState()
        }
        message = nil
    }
}

extension WatchConnectivityStore: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor [weak self] in
            self?.isPhoneReachable = session.isReachable
            self?.apply(session.receivedApplicationContext)
            self?.message = error?.localizedDescription
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor [weak self] in self?.isPhoneReachable = session.isReachable }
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
              let id = Int64(rawID) else { return }
        let isMetadata = file.metadata?["watchMusicMetadata"] as? Bool == true
        let extensionName = isMetadata ? "json" : "m4a"
        let directory = Self.musicDirectory
        let destination = directory.appendingPathComponent("\(id).\(extensionName)")
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: file.fileURL, to: destination)
            Task { @MainActor [weak self] in
                self?.refreshDownloadedTracks()
                if self?.downloadedIDs.contains(id) == true {
                    self?.message = "已保存歌曲到手表离线曲库。"
                } else {
                    self?.message = "正在接收歌曲音频和歌词文件。"
                }
            }
        } catch {
            Task { @MainActor [weak self] in
                self?.message = "保存歌曲到手表失败：\(error.localizedDescription)"
            }
        }
    }
}

extension WatchConnectivityStore: AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard player === audioPlayer else { return }
        updateLocalPlaybackState()
        snapshot.isPlaying = false
        playNextOfflineTrack(by: 1)
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        guard player === audioPlayer else { return }
        message = error?.localizedDescription ?? "手表无法解码这首歌曲。"
        snapshot.isPlaying = false
    }
}
