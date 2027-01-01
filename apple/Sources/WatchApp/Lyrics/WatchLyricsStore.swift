import Combine
import Foundation

@MainActor
final class WatchLyricsStore: ObservableObject {
    @Published private(set) var songID: Int64?
    @Published private(set) var lyrics: [WatchLyricLine] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let api: WatchConnectivityStore

    init(api: WatchConnectivityStore) {
        self.api = api
    }

    func load(songID: Int64?) async {
        self.songID = songID
        lyrics = songID.map { api.lyrics(id: $0) } ?? []
        errorMessage = lyrics.isEmpty ? L10n.string("ui.watch.lyrics.no_synced_lyrics") : nil
    }
}
