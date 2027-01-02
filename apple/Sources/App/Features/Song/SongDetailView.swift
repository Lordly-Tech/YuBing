import SwiftUI

struct SongDetailView: View {
    let song: Song
    var showsDismissButton = false

    @Environment(\.dismiss) private var dismiss
    @Environment(PlayerStore.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(LyricsStore.self) private var lyricsStore
    @State private var parsedLyrics: [LyricLine] = []
    @State private var isLoadingLyrics = true
    @State private var showsPlaylistSheet = false

    var body: some View {
        List {
            Section {
                SongCreditsHeaderView(song: song)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)

            Section {
                NavigationLink {
                    SongLyricsReaderView(song: song, lyrics: parsedLyrics, isPureMusic: false, isLoading: isLoadingLyrics)
                } label: {
                    Label("ui.song.credits.view_lyrics", systemImage: "quote.bubble")
                }
                if song.durationMS > 0 {
                    LabeledContent("ui.offline.duration", value: song.durationText)
                }
            }

            if !song.artists.isEmpty {
                Section("ui.library.artists") {
                    ForEach(song.artists) { artist in
                        NavigationLink(value: MusicRoute.artist(artist.id)) {
                            HStack(spacing: 12) {
                                ArtworkImage(url: artist.artworkURL, cornerRadius: 999).frame(width: 44, height: 44)
                                Text(artist.name)
                            }
                        }
                        .musicMatchedTransitionSource(for: .artist(artist.id))
                    }
                }
            }
            if let album = song.album, !album.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Section("ui.common.album") {
                    NavigationLink(value: MusicRoute.album(album)) {
                        HStack(spacing: 12) {
                            ArtworkImage(url: album.artworkURL, cornerRadius: 8).frame(width: 44, height: 44)
                            album.markedTitle.font(.body.weight(.medium)).lineLimit(1)
                        }
                    }
                    .musicMatchedTransitionSource(for: .album(album))
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDismissButton {
                ToolbarItem(placement: .topBarLeading) {
                    Button("ui.common.close", systemImage: "xmark") { dismiss() }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { library.toggle(song: song) } label: {
                        Label(library.contains(song: song) ? L10n.string("ui.song.unlike") : L10n.string("ui.song.like"),
                              systemImage: library.contains(song: song) ? "star.fill" : "star")
                    }
                    Button("ui.player.play_next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                        Task { await player.playNext(song) }
                    }
                    Button("ui.playlists.add_to", systemImage: "text.badge.plus") { showsPlaylistSheet = true }
                } label: { MusicToolbarSymbol(systemName: "ellipsis") }
            }
        }
        .sheet(isPresented: $showsPlaylistSheet) {
            AddToPlaylistSheet(song: song)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .task(id: song.id) {
            isLoadingLyrics = true
            defer { isLoadingLyrics = false }
            parsedLyrics = (try? await lyricsStore.fetch(for: song)) ?? []
        }
    }
}
