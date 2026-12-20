#if os(iOS)
import Foundation
import Observation
import WatchConnectivity

@MainActor
@Observable
final class PhoneWatchSyncService: NSObject {
    private let library: LibraryStore
    private let player: PlayerStore
    private var publishTask: Task<Void, Never>?
    private var lastSnapshot: WatchMusicSnapshot?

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

    private func makeSnapshot() -> WatchMusicSnapshot {
        let tracks = library.songs.prefix(100).map {
            WatchMusicTrack(id: $0.id, title: $0.name, artist: $0.artistText)
        }
        let queue = player.queue.prefix(50).map {
            WatchMusicTrack(id: $0.id, title: $0.name, artist: $0.artistText)
        }
        return WatchMusicSnapshot(
            tracks: tracks,
            queue: queue,
            lyrics: player.watchLyrics,
            currentTrackID: player.currentSong?.id,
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
                      let song = self.library.songs.first(where: { $0.id == id }) else { return }
                await self.player.play(song, in: self.library.songs)
            case .playFromQueue:
                guard let id = command.trackID,
                      let index = self.player.queue.firstIndex(where: { $0.id == id }) else { return }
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
            }
            self.publish(force: true)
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
}
#endif
