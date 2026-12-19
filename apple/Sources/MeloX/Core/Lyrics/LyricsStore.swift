import Foundation
import Observation

@MainActor
@Observable
final class LyricsStore {
    private(set) var songID: Int?
    private(set) var lyrics: [LyricLine] = []
    private(set) var plainText: String?
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var revision = 0

    @ObservationIgnored private let localMusic: LocalMusicLibrary
    @ObservationIgnored private var loadGeneration = 0

    init(localMusic: LocalMusicLibrary = .shared) {
        self.localMusic = localMusic
    }

    func load(for song: Song?) async {
        loadGeneration += 1
        let generation = loadGeneration
        songID = song?.id
        lyrics = []
        plainText = nil
        errorMessage = nil
        isLoading = song != nil
        revision += 1
        guard let song else { return }
        defer { if generation == loadGeneration { isLoading = false; revision += 1 } }
        do {
            let loaded = try await localMusic.localLyrics(
                for: song.id,
                metadataTitle: song.name
            )
            try Task.checkCancellation()
            guard generation == loadGeneration else { return }
            lyrics = loaded?.lines ?? []
            plainText = loaded?.plainText
            if loaded == nil { errorMessage = L10n.string("ui.error.lyrics.unavailable") }
        } catch is CancellationError {
            return
        } catch {
            if generation == loadGeneration { errorMessage = error.localizedDescription }
        }
    }

    func fetch(for song: Song) async throws -> [LyricLine] {
        try await localMusic.localLyrics(
            for: song.id,
            metadataTitle: song.name
        )?.lines ?? []
    }
}
