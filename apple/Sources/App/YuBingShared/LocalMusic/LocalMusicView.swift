import SwiftUI

struct LocalMusicView: View {
    let player: PlayerStore
    let lyrics: LyricsStore
    var query = ""
    @Environment(LibraryStore.self) private var library
    @Environment(PhoneWatchSyncService.self) private var watchSync
    @State private var removal: [Song] = []
    @State private var selection = MusicImport.audio
    @State private var importing = false
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var editing: Song?
    @State private var selecting = false
    @State private var selected = Set<Int>()
    @State private var showingHistory = false

    private var remote: Bool { library.network.selectedID != nil }

    private var filtered: [Song] {
        filterMusicCollectionTracks(library.songs, query: normalizedLibrarySearchQuery(query))
    }

    var body: some View {
        let songs = filtered
        List {
            if remote && library.songs.isEmpty {
                ContentUnavailableView("ui.songs.empty", systemImage: "music.note.list")
            } else if library.songs.isEmpty && library.phase == .loaded {
                ContentUnavailableView {
                    Label("ui.local_music.title", systemImage: "music.note")
                } actions: {
                    Button("ui.local_music.import") { select(.audio) }.buttonStyle(.borderedProminent)
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            if !songs.isEmpty && !selecting {
                Button { Task { await player.playAll(songs) } } label: {
                    Label("ui.common.play_all", systemImage: "play.fill")
                }
                .accessibilityIdentifier("local-play-all")
            }
            ForEach(songs) { song in
                row(song, in: songs)
            }
        }
        .listStyle(.plain)
        .tint(Color("AccentColor"))
        .disabled(busy)
        .overlay {
            if busy || (!remote && library.songs.isEmpty && library.phase == .loading) {
                ProgressView()
            } else if !library.songs.isEmpty && songs.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if selecting {
                    Button("ui.common.cancel") { endSelection() }
                } else if !songs.isEmpty {
                    Button("ui.batch.select", systemImage: "checkmark.circle") { selecting = true }
                        .accessibilityIdentifier("library-select")
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if selecting { batchActions(songs) }
        }
        .onChange(of: library.songs.map(\.id)) { _, ids in
            selected.formIntersection(ids)
            if ids.isEmpty { endSelection() }
        }
        .modifier(MusicImporter(selection: $selection, importing: $importing, showingHistory: $showingHistory))
        .sheet(item: $editing) { SongMetadataEditor(song: $0) }
        .refreshable {
            if remote { return await library.refreshSelectedSource() }
            do { try await library.localMusic.rescanFolders() }
            catch is CancellationError { return }
            catch { errorMessage = error.localizedDescription }
            await library.refresh()
            await player.reconcileLibrary()
            if let song = player.currentSong {
                await lyrics.load(for: song)
                if player.currentSong?.id == song.id, lyrics.songID == song.id {
                    player.setNowPlayingLyrics(lyrics.lyrics, for: song.id)
                }
            }
        }
        .confirmationDialog(L10n.string(removal.count > 1 ? "ui.batch.remove_title" : "ui.offline.remove.title"), isPresented: Binding(
            get: { !removal.isEmpty }, set: { if !$0 { removal = [] } }
        ), titleVisibility: .visible, presenting: removal) { targets in
            Button("ui.local_music.remove", role: .destructive) { Task { await remove(targets) } }
            Button("ui.common.cancel", role: .cancel) {}
        } message: { targets in
            if targets.count == 1, let song = targets.first {
                Text(L10n.format(library.isFolderTrack(song.id)
                    ? "ui.local_music.remove_folder" : "ui.local_music.remove_copy", song.name))
            } else {
                Text(L10n.format("ui.batch.remove_message", targets.count))
            }
        }
        .alert("ui.error.operation_failed.title", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) { Button("ui.common.ok") {} } message: { Text(errorMessage ?? "") }
    }

    private func row(_ song: Song, in songs: [Song]) -> some View {
        Button {
            if selecting {
                if !selected.insert(song.id).inserted { selected.remove(song.id) }
            } else { Task { await player.play(song, in: songs) } }
        } label: {
            HStack {
                if selecting {
                    Image(systemName: selected.contains(song.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(.tint)
                }
                TrackRowView(song: song, showsArtwork: true, onImportLyrics: {
                    select(.lyrics(song.id))
                }, onRemove: remote ? nil : { removal = [song] })
                    .allowsHitTesting(!selecting)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("local-track-\(song.name)")
        .accessibilityAddTraits(selected.contains(song.id) ? .isSelected : [])
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !selecting {
                Button("ui.metadata.edit", systemImage: "pencil") { editing = song }
                    .tint(Color("AccentColor")).accessibilityIdentifier("library-edit")
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if !selecting {
                Button("ui.transfer.watch", systemImage: "applewatch") { transfer([song.id]) }
                    .tint(Color("AccentColor")).accessibilityIdentifier("library-watch")
            }
        }
    }

    private func batchActions(_ songs: [Song]) -> some View {
        let visible = Set(songs.map(\.id))
        let allSelected = !visible.isEmpty && visible.isSubset(of: selected)
        return HStack(spacing: 12) {
            Button {
                if allSelected { selected.subtract(visible) } else { selected.formUnion(visible) }
            } label: {
                Label(allSelected ? "ui.batch.none" : "ui.batch.all", systemImage: allSelected ? "checkmark.circle.fill" : "checkmark.circle")
                    .labelStyle(.titleAndIcon)
                    .font(.subheadline.weight(.medium))
            }
            .foregroundStyle(Color("AccentColor"))
            .disabled(visible.isEmpty)
            .accessibilityIdentifier("batch-all")
            Text(L10n.format("ui.batch.count", selected.count))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button("ui.transfer.watch", systemImage: "applewatch") {
                transfer(library.songs.map(\.id).filter(selected.contains))
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(Color("AccentColor"))
            .disabled(selected.isEmpty)
            .accessibilityIdentifier("batch-watch")
            if !remote {
                Button("ui.local_music.remove", systemImage: "trash", role: .destructive) {
                    removal = library.songs.filter { selected.contains($0.id) }
                }
                .labelStyle(.iconOnly)
                .disabled(selected.isEmpty)
                .accessibilityIdentifier("batch-remove")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(uiColor: .systemGroupedBackground))
        .tint(Color("AccentColor"))
    }

    private func endSelection() {
        selected.removeAll()
        selecting = false
    }

    private func transfer(_ ids: [Int]) {
        watchSync.syncOffline(trackIDs: ids)
        endSelection()
        showingHistory = true
    }

    private func remove(_ songs: [Song]) async {
        guard !remote, songs.allSatisfy({ !ServiceTrack.isRemote($0.id) }) else { return }
        busy = true
        defer { busy = false }
        endSelection()
        var failures: [String] = []
        for song in songs {
            do { try await library.localMusic.removeFromLibrary(song.id) }
            catch { failures.append(song.name + " · " + error.localizedDescription) }
        }
        await library.refresh()
        await player.reconcileLibrary()
        if !failures.isEmpty { errorMessage = failures.joined(separator: "\n") }
    }

    private func select(_ selection: MusicImport) {
        self.selection = selection
        importing = true
    }
}
