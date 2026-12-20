import SwiftUI
import UniformTypeIdentifiers

struct NowPlayingSongActions: View {
    @Environment(\.openMusicRoute) private var openMusicRoute
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player
    @Environment(LyricsStore.self) private var lyricsStore

    let song: Song
    var showsFavoriteButton = true

    @State private var presentedSheet: NowPlayingSongSheet?
    @State private var importsLyrics = false
    @State private var lyricImportError: String?
    var body: some View {
        HStack(spacing: 10) {
            if showsFavoriteButton {
                favoriteButton
            }
            songMenu
        }
        .sheet(item: $presentedSheet) { sheet in
            switch sheet {
            case .addToPlaylist(let selectedSong):
                AddToPlaylistSheet(song: selectedSong)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            case .lyricTiming(let selectedSong):
                SongLyricTimingSheet(song: selectedSong)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            case .sleepTimer:
                PlaybackSleepTimerSheet()
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            case .equalizer:
                NavigationStack {
                    EqualizerSettingsView()
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)

            }
        }
        .fileImporter(isPresented: $importsLyrics, allowedContentTypes: LocalLyricsDocument.contentTypes) { result in
            Task {
                do {
                    try await library.localMusic.importLyrics(result.get(), for: song.id)
                    guard player.currentSong?.id == song.id else { return }
                    await lyricsStore.load(for: song)
                    if player.currentSong?.id == song.id, lyricsStore.songID == song.id {
                        player.setNowPlayingLyrics(lyricsStore.lyrics, for: song.id)
                    }
                } catch { lyricImportError = error.localizedDescription }
            }
        }
        .alert("ui.error.operation_failed.title", isPresented: Binding(
            get: { lyricImportError != nil }, set: { if !$0 { lyricImportError = nil } }
        )) {
            Button("ui.common.ok", role: .cancel) { lyricImportError = nil }
        } message: {
            Text(lyricImportError ?? "")
        }
    }

    private var favoriteButton: some View {
        Button {
            library.toggle(song: song)
        } label: {
            Image(
                systemName: library.contains(song: song)
                    ? "star.fill"
                    : "star"
            )
            .font(.title3.weight(.medium))
            .frame(width: 40, height: 40)
            .background(.white.opacity(0.13), in: .circle)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            library.contains(song: song)
                ? L10n.string("ui.common.unfavorite")
                : L10n.string("ui.common.favorite")
        )
        .accessibilityIdentifier("player-favorite")
    }
    private var songMenu: some View {
        Menu {
            Button {
                importsLyrics = true
            } label: {
                Label("ui.local_music.import_lyrics", systemImage: "text.quote")
            }

            Button {
                presentedSheet = .equalizer
            } label: {
                Label("ui.settings.equalizer.title", systemImage: "slider.vertical.3")
            }

            Button {
                presentedSheet = .lyricTiming(song)
            } label: {
                Label("ui.lyric_timing.title", systemImage: "clock.arrow.2.circlepath")
            }

            Divider()
            Button {
                presentedSheet = .sleepTimer
            } label: {
                Label(
                    player.sleepTimer.isActive
                        ? L10n.string("ui.sleep_timer.active")
                        : L10n.string("ui.sleep_timer.title"),
                    systemImage: "timer"
                )
            }

            Divider()
            ControlGroup {
                Button {
                    presentedSheet = .addToPlaylist(song)
                } label: {
                    Label(
                        "ui.playlists.add_to",
                        systemImage: "plus.circle"
                    )
                }
                Button {
                    library.toggle(song: song)
                } label: {
                    Label(
                        library.contains(song: song)
                            ? L10n.string("ui.common.unfavorite")
                            : L10n.string("ui.common.favorite"),
                        systemImage: library.contains(song: song)
                            ? "star.fill"
                            : "star"
                    )
                }

            }
            Button {
                openMusicRoute(.song(song))
            } label: {
                Label("ui.song.credits.title", systemImage: "info.circle")
            }

            Divider()
            Button {
                player.addToPlaybackQueue(song)
            } label: {
                Label(
                    "ui.player.add_to_queue",
                    systemImage: "text.badge.plus"
                )
            }

            Divider()
            if let album = song.album, !album.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    openMusicRoute(.album(album))
                } label: {
                    Label(
                        L10n.format("ui.album.go_to", album.name),
                        systemImage: "music.note.list"
                    )
                }
            }
            if let artist = song.artists.first, song.artists.count == 1 {
                Button {
                    openMusicRoute(.artist(artist.id))
                } label: {
                    Label(
                        L10n.format("ui.artist.go_to", artist.name),
                        systemImage: "music.microphone"
                    )
                }
            } else if !song.artists.isEmpty {
                Menu {
                    ForEach(song.artists) { artist in
                        Button {
                            openMusicRoute(.artist(artist.id))
                        } label: {
                            Text(artist.name)
                        }
                    }
                } label: {
                    Label("ui.artist.go_to_generic", systemImage: "music.microphone")
                }
            }

        } label: {
            Image(systemName: "ellipsis")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(.white.opacity(0.15), in: .circle)
                .contentShape(.circle)
        }
        .tint(.white)
        .menuOrder(.fixed)
        .accessibilityLabel("ui.common.more")
        .accessibilityIdentifier("player-more")
    }

}

private enum NowPlayingSongSheet: Identifiable {
    case addToPlaylist(Song)
    case sleepTimer
    case equalizer
    case lyricTiming(Song)

    var id: String {
        switch self {
        case .addToPlaylist(let song): "add-to-playlist-\(song.id)"
        case .sleepTimer: "sleep-timer"
        case .equalizer: "equalizer"
        case .lyricTiming(let song): "lyric-timing-\(song.id)"
        }
    }
}

private struct SongLyricTimingSheet: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PlayerStore.self) private var player
    @Environment(\.dismiss) private var dismiss
    let song: Song

    private var offset: Int { settings.lyricOffsetMS(for: song.id) }

    private func adjust(_ milliseconds: Int) {
        settings.setLyricOffsetMS(milliseconds, for: song.id)
        if player.currentSong?.id == song.id {
            player.applySystemNowPlayingLyricsPreference()
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Text(song.name).font(.headline).lineLimit(2)
                    Text(verbatim: String(format: "%+.1f s", Double(offset) / 1_000))
                        .font(.largeTitle.monospacedDigit().bold())
                        .contentTransition(.numericText())
                        .accessibilityIdentifier("timing-offset")
                    HStack(spacing: 18) {
                        Button("ui.lyric_timing.later") { adjust(offset - 100) }
                            .accessibilityIdentifier("timing-later")
                            .disabled(offset <= -30_000)
                        Button("ui.lyric_timing.earlier") { adjust(offset + 100) }
                            .accessibilityIdentifier("timing-earlier")
                            .disabled(offset >= 30_000)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    Text("ui.lyric_timing.hint")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("ui.lyric_timing.reset") { adjust(0) }
                        .accessibilityIdentifier("timing-reset")
                        .disabled(offset == 0)
                }
                .multilineTextAlignment(.center)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("ui.lyric_timing.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("ui.common.done") { dismiss() }
                }
            }
        }
    }
}
