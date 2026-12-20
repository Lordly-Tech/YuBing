import SwiftUI
import UniformTypeIdentifiers

struct LocalMusicView: View {
    private enum ImportSelection: Equatable {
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

    let player: PlayerStore
    let lyrics: LyricsStore
    var query = ""
    @Environment(LibraryStore.self) private var library
    @Environment(PhoneWatchSyncService.self) private var watchSync
    @State private var removeCandidate: Song?
    @State private var selection = ImportSelection.audio
    @State private var importing = false
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var showsWiFiTransfer = false
    @State private var showsWatchSync = false

    private var filtered: [Song] {
        filterMusicCollectionTracks(library.songs, query: normalizedLibrarySearchQuery(query))
    }

    var body: some View {
        let songs = filtered
        List {
            if !songs.isEmpty {
                Button {
                    Task { await player.playAll(songs) }
                } label: {
                    Label("ui.common.play_all", systemImage: "play.fill")
                }
                .accessibilityIdentifier("local-play-all")
            }
            ForEach(songs) { song in
                Button {
                    Task { await player.play(song, in: songs) }
                } label: {
                    TrackRowView(song: song, showsArtwork: true, onImportLyrics: {
                        select(.lyrics(song.id))
                    }, onRemove: {
                        removeCandidate = song
                    })
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("local-track-\(song.name)")
            }
            if let message = watchSync.offlineSyncMessage {
                Section("Apple Watch") {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if busy || (library.songs.isEmpty && library.phase == .loading) {
                ProgressView()
            } else if library.songs.isEmpty {
                ContentUnavailableView {
                    Label("ui.local_music.title", systemImage: "music.note")
                } description: {
                    Text("ui.local_music.empty")
                } actions: {
                    Button("ui.local_music.import") { select(.audio) }
                        .buttonStyle(.borderedProminent)
                }
            } else if songs.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .toolbar {
            Menu("ui.local_music.add", systemImage: "plus") {
                Button("ui.local_music.wifi.title", systemImage: "wifi") {
                    showsWiFiTransfer = true
                }
                Button("同步到 Apple Watch 离线播放", systemImage: "applewatch") {
                    showsWatchSync = true
                }
                .disabled(library.songs.isEmpty)
                Button("ui.local_music.scan", systemImage: "folder") { select(.folder) }
                Button("ui.local_music.import", systemImage: "music.note") { select(.audio) }
                Button("ui.player.shuffle", systemImage: "shuffle") {
                    Task { await player.playAll(songs, shuffled: true) }
                }.disabled(songs.isEmpty)
            }
            .disabled(busy)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: selection.types,
                      allowsMultipleSelection: selection == .audio) { result in
            Task { await handleImport(result) }
        }
        .sheet(isPresented: $showsWiFiTransfer, onDismiss: {
            Task { await updateLibraryAndLyrics() }
        }) {
            LocalMusicTransferSheet(library: library.localMusic)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showsWatchSync) {
            WatchOfflineSyncSheet()
        }
        .refreshable {
            do { try await library.localMusic.rescanFolders() }
            catch is CancellationError { return }
            catch { errorMessage = error.localizedDescription }
            await updateLibraryAndLyrics()
        }
        .confirmationDialog("ui.offline.remove.title", isPresented: Binding(
            get: { removeCandidate != nil }, set: { if !$0 { removeCandidate = nil } }
        ), titleVisibility: .visible, presenting: removeCandidate) { song in
            Button("ui.local_music.remove", role: .destructive) {
                Task {
                    do { try await library.localMusic.removeFromLibrary(song.id) }
                    catch { errorMessage = error.localizedDescription }
                    await library.refresh()
                    await player.reconcileLibrary()
                }
            }
            Button("ui.common.cancel", role: .cancel) {}
        } message: { song in
            Text(L10n.format(library.isFolderTrack(song.id)
                ? "ui.local_music.remove_folder"
                : "ui.local_music.remove_copy", song.name))
        }
        .alert("ui.error.operation_failed.title", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) { Button("ui.common.ok") {} } message: { Text(errorMessage ?? "") }
    }

    private func select(_ selection: ImportSelection) {
        self.selection = selection
        importing = true
    }

    private func handleImport(_ result: Result<[URL], Error>) async {
        busy = true
        defer { busy = false }
        do {
            for url in try result.get() {
                do {
                    switch selection {
                    case .audio: try await library.localMusic.importFile(url)
                    case .folder:
                        try await library.localMusic.scan(url)
                    case .lyrics(let id):
                        try await library.localMusic.importLyrics(url, for: id)
                        await refreshLyrics(for: id)
                    }
                } catch { errorMessage = url.lastPathComponent + " · " + error.localizedDescription }
            }
        } catch { errorMessage = error.localizedDescription }
        if selection == .folder { await updateLibraryAndLyrics() }
        else { await library.refresh() }
    }

    private func updateLibraryAndLyrics() async {
        await library.refresh()
        await player.reconcileLibrary()
        if let id = player.currentSong?.id { await refreshLyrics(for: id) }
    }

    private func refreshLyrics(for id: Int) async {
        guard let song = player.currentSong, song.id == id else { return }
        await lyrics.load(for: song)
        if player.currentSong?.id == id, lyrics.songID == id {
            player.setNowPlayingLyrics(lyrics.lyrics, for: id)
        }
    }
}
