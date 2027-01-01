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
    private var publishTask: Task<Void, Never>?
    private var lastSnapshot: WatchMusicSnapshot?
    private var offlineSyncTask: Task<Void, Never>?
    private var pendingOfflineTrackIDs: [Int] = []
    private var scheduledOfflineTrackIDs = Set<Int>()
    private var transferredExports: [Int: [URL]] = [:]
    private var remainingTransfers: [Int: Int] = [:]

    private var artworkURL: URL?
    private var artworkTask: Task<Void, Never>?
    private var artwork: Data?
    private var lastCatalog: WatchCatalog?
    private var catalogDirty = true
    private var favoriteReceipt: UUID? = UserDefaults.standard.string(forKey: "watch.favoriteReceipt").flatMap(UUID.init(uuidString:))
    private var observingCatalog = false
    private var catalogInFlight: URL?
    private var lyricsInFlight: URL?
    private var lyricsKey: LyricsKey?
    private var lyricsToken: UUID?

    private struct LyricsKey: Equatable {
        let id: Int?
        let revision: Int
        let offset: TimeInterval
    }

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

    private func watchTrack(_ song: Song) -> WatchMusicTrack {
        WatchMusicTrack(id: Int64(song.id), title: song.name, artist: song.artistText,
                        album: song.album?.name, durationMS: song.durationMS, trackNumber: song.trackNumber,
                        albumID: Int64(song.shelfAlbumID), disc: song.disc.flatMap(Int.init),
                        artists: song.artists.count > 1 ? song.artists.map(\.name) : nil)
    }

    // A whole library belongs in a file, never in the frequently updated player context.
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

    nonisolated private static func thumbnail(_ url: URL?, byteLimit: Int) async -> Data? {
        guard let url, let source = try? await ArtworkDataLoader.data(from: url, preferredPixelSize: 400) else { return nil }
        return await Task.detached(priority: .utility) {
            ArtworkThumbnailEncoder.jpegData(from: source, maximumPixelSize: 400, maximumByteCount: byteLimit)
        }.value
    }

    private func prepareArtwork() {
        let url = player.currentSong?.album?.artworkURL
        guard artworkURL != url else { return }
        artworkURL = url
        artworkTask?.cancel()
        artwork = nil
        guard let url else { return }
        artworkTask = Task { [weak self] in
            let cover = await Self.thumbnail(url, byteLimit: 24_000)
            guard !Task.isCancelled, self?.artworkURL == url else { return }
            self?.artwork = cover
            self?.publish()
        }
    }

    private func publishLyrics(_ session: WCSession) {
        let key = LyricsKey(id: player.currentSong?.id, revision: player.lyricRevision, offset: player.songLyricOffset)
        guard key != lyricsKey else { return }
        lyricsToken = nil
        guard session.isReachable, lyricsInFlight == nil else { return }
        guard let document = player.watchLyricsDocument else { lyricsKey = key; return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("YuBing-Lyrics-\(document.token).json")
        do {
            try JSONEncoder().encode(document).write(to: url, options: .atomic)
            lyricsInFlight = url
            lyricsToken = document.token
            lyricsKey = key
            session.transferFile(url, metadata: ["watchLyrics": true])
        } catch { try? FileManager.default.removeItem(at: url) }
    }

    private func makeSnapshot() -> WatchMusicSnapshot {
        let tracks = library.songs.prefix(100).map(watchTrack)
        let start = max(0, min(player.currentIndex - 10, player.queue.count - 50))
        let queue = player.queue.dropFirst(start).prefix(50).map(watchTrack)
        let quality = player.currentAudioInfo.map { $0.isHiRes ? "hiResolution" : ($0.isLossless == true ? "lossless" : "high") }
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
            updatedAt: Date(),
            isShuffled: player.isShuffled, repeatMode: player.repeatMode.rawValue,
            artwork: artwork, quality: quality, lyricsToken: lyricsToken,
            recentTrackIDs: library.recentTrackIDs.prefix(150).map(Int64.init)
        )
    }

    private func publish(force: Bool = false) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated,
              session.isPaired,
              session.isWatchAppInstalled else { return }
        publishCatalog(session)
        publishLyrics(session)
        prepareArtwork()
        let snapshot = makeSnapshot()
        if !force, let previous = lastSnapshot,
           previous.artwork == snapshot.artwork, previous.quality == snapshot.quality,
           previous.repeatMode == snapshot.repeatMode, previous.isShuffled == snapshot.isShuffled,
           previous.tracks == snapshot.tracks, previous.recentTrackIDs == snapshot.recentTrackIDs,
           previous.queue == snapshot.queue,
           previous.lyricsToken == snapshot.lyricsToken, previous.lyrics == snapshot.lyrics,
           previous.currentTrackID == snapshot.currentTrackID,
           previous.currentTitle == snapshot.currentTitle,
           previous.currentArtist == snapshot.currentArtist,
           previous.isPlaying == snapshot.isPlaying,
           Int(previous.progress) == Int(snapshot.progress),
           Int(previous.duration) == Int(snapshot.duration) {
            return
        }
        do {
            var context = snapshot
            var data = try JSONEncoder().encode(context)
            // Retain the playback clock and active line when metadata or syllables are unusually large.
            if data.count > 60_000 { context.tracks = []; data = try JSONEncoder().encode(context) }
            if data.count > 60_000 { context.queue = context.queue.map {
                WatchMusicTrack(id: $0.id, title: $0.title, artist: $0.artist, durationMS: $0.durationMS)
            }; data = try JSONEncoder().encode(context) }
            if data.count > 60_000 { context.artwork = nil; data = try JSONEncoder().encode(context) }
            if data.count > 60_000 { context.queue = []; data = try JSONEncoder().encode(context) }
            if data.count > 60_000 {
                context.lyrics = context.lyrics.map { WatchMusicLyric(id: $0.id, time: $0.time, text: $0.text,
                                                                      translation: $0.translation, duration: $0.duration) }
                data = try JSONEncoder().encode(context)
            }
            if data.count > 60_000 { context.lyrics = []; data = try JSONEncoder().encode(context) }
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
                let all = Dictionary(library.allSongs.map { (Int64($0.id), $0) }, uniquingKeysWith: { first, _ in first })
                guard let song = all[id] else { return }
                let selection = command.trackIDs.prefix(500).compactMap { all[$0] }
                let source = selection.contains(where: { $0.id == trackID }) ? selection :
                    (ServiceTrack.isRemote(trackID) ? library.network.songs(for: trackID) : library.localSongs)
                await player.play(song, in: source)
            case .mode:
                if let shuffle = command.enabled, shuffle != player.isShuffled { player.toggleShuffle() }
                if let raw = command.repeatMode, let mode = RepeatMode(rawValue: raw) {
                    for _ in RepeatMode.allCases where player.repeatMode != mode { player.cycleRepeatMode() }
                }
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
                if lyricsInFlight == nil { lyricsKey = nil }
                if catalogInFlight == nil { lastCatalog = nil; catalogDirty = true }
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
        if fileTransfer.file.metadata?["watchLyrics"] as? Bool == true {
            let url = fileTransfer.file.fileURL
            try? FileManager.default.removeItem(at: url)
            Task { @MainActor [weak self] in
                guard let self, lyricsInFlight == url else { return }
                lyricsInFlight = nil
                if error != nil { lyricsKey = nil; lyricsToken = nil }
            }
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
