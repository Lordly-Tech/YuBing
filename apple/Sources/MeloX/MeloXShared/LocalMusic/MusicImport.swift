import SwiftUI
import UniformTypeIdentifiers

enum MusicImport: Equatable {
    case audio, folder
    case lyrics(Int)

    var types: [UTType] {
        switch self {
        case .audio:
            [UTType.audio] + LocalMusicLibrary.audioExtensions.compactMap {
                UTType(filenameExtension: $0, conformingTo: .audio)
            }
        case .folder: [.folder]
        case .lyrics: LocalLyricsDocument.contentTypes
        }
    }
}

extension MusicImport {
    var kind: TransferHistory.Kind {
        switch self {
        case .audio: .file
        case .folder: .folder
        case .lyrics: .lyrics
        }
    }
}

struct MusicImporter: ViewModifier {
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player
    @Environment(LyricsStore.self) private var lyrics
    @Binding var selection: MusicImport
    @Binding var importing: Bool
    @Binding var showingHistory: Bool
    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $importing, allowedContentTypes: selection.types,
                          allowsMultipleSelection: selection == .audio) { result in
                switch result {
                case .success(let urls) where !urls.isEmpty:
                    let operation = selection
                    let jobs = library.transfers.enqueue(operation.kind, urls.map(\.lastPathComponent))
                    showingHistory = true
                    Task { await handleImport(urls, jobs: jobs, operation: operation) }
                case .failure(let error): errorMessage = error.localizedDescription
                default: break
                }
            }
            .sheet(isPresented: $showingHistory) { TransferHistorySheet() }
            .alert("ui.error.operation_failed.title", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) { Button("ui.common.ok") {} } message: { Text(errorMessage ?? "") }
    }

    private func handleImport(_ urls: [URL], jobs: [UUID], operation: MusicImport) async {
        let history = library.transfers
        for (url, job) in zip(urls, jobs) {
            history.update(job, .preparing)
            do {
                switch operation {
                case .audio: try await library.localMusic.importFile(url)
                case .folder:
                    try await library.localMusic.scan(url) { count in
                        await history.update(job, .preparing, count: count)
                    }
                case .lyrics(let id):
                    try await library.localMusic.importLyrics(url, for: id)
                    await refreshLyrics(for: id)
                }
                history.update(job, .completed)
            } catch { history.update(job, .failed, detail: error.localizedDescription) }
        }
        await library.refresh()
        await player.reconcileLibrary()
        if operation == .folder, let id = player.currentSong?.id { await refreshLyrics(for: id) }
    }

    private func refreshLyrics(for id: Int) async {
        guard let song = player.currentSong, song.id == id else { return }
        await lyrics.load(for: song)
        if player.currentSong?.id == id, lyrics.songID == id {
            player.setNowPlayingLyrics(lyrics.lyrics, for: id)
        }
    }
}
