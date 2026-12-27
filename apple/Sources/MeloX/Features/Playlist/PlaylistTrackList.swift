import SwiftUI

struct PlaylistTrackList: View {
    @Environment(AppSettings.self) private var settings
    @State private var editing: Song?
    @Environment(PhoneWatchSyncService.self) private var watchSync
    @State private var showingHistory = false
    let tracks: [Song]
    let searchQuery: String
    let sourceID: Int
    let albumArtworkURL: URL?
    var onPlaySong: ((Song) async -> Void)?
    var onRemoveSong: ((Song) -> Void)?
    var highlightedSongID: Int?

    var body: some View {
        let keywords = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let entries = tracks.enumerated().filter { keywords.isEmpty || musicCollectionTrackMatches($0.element, keywords: keywords) }
        let visibleTracks = keywords.isEmpty ? tracks : entries.map(\.element)
        if entries.isEmpty {
            ContentUnavailableView("ui.songs.empty", systemImage: "music.note.list")
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, minHeight: 180)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(entries, id: \.element.id) { index, song in
                    PlaylistTrackRow(
                        song: song,
                        tracks: visibleTracks,
                        sourceID: sourceID,
                        index: index,
                        showsArtwork: settings.showsCollectionTrackArtwork,
                        albumArtworkURL: albumArtworkURL,
                        onPlaySong: keywords.isEmpty ? onPlaySong : nil,
                        onRemoveSong: onRemoveSong,
                        isHighlighted: highlightedSongID == song.id,
                        edit: { editing = song },
                        sendToWatch: {
                            watchSync.syncOffline(trackIDs: [song.id])
                            showingHistory = true
                        }
                    )
                    .id(song.id)

                    if index != entries.last?.offset {
                        Divider()
                            .overlay(Color.primary.opacity(0.12))
                            .padding(
                                .leading,
                                (settings.showsCollectionTrackArtwork ? 80 : 72)
                            )
                            .padding(.trailing, 20)
                    }
                }
            }
            .sheet(isPresented: $showingHistory) { TransferHistorySheet() }
            .sheet(item: $editing) { SongMetadataEditor(song: $0) }
        }
    }

}

private struct PlaylistTrackRow: View {
    let song: Song
    let tracks: [Song]
    let sourceID: Int
    let index: Int
    let showsArtwork: Bool
    let albumArtworkURL: URL?
    let onPlaySong: ((Song) async -> Void)?
    let onRemoveSong: ((Song) -> Void)?
    let isHighlighted: Bool
    let edit: () -> Void
    let sendToWatch: () -> Void

    @Environment(\.openMusicRoute) private var openMusicRoute
    @Environment(PlayerStore.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(\.musicCollectionDetailMetrics) private var detailMetrics

    @State private var showsPlaylistSheet = false

    private var isCurrentSong: Bool {
        player.currentSong?.id == song.id
    }

    var body: some View {
        // The collection already scrolls vertically. Give each row its own horizontal
        // snap points so a swipe never has to compete with the parent pan gesture.
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                trackContent.containerRelativeFrame(.horizontal)
                Button(action: edit) {
                    Image(systemName: "pencil")
                        .font(.title3.weight(.medium))
                        .frame(width: 76)
                        .frame(maxHeight: .infinity)
                        .foregroundStyle(.white)
                        .background(Color(red: 0.58, green: 0.38, blue: 0.08))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("ui.metadata.edit")
                .accessibilityIdentifier("collection-edit")
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var trackContent: some View {
        HStack(spacing: 4) {
            Button(action: playOrPause) {
                HStack(spacing: 12) {
                    if showsArtwork {
                        ArtworkImage(url: song.album?.artworkURL(dimension: 160) ?? albumArtworkURL, cornerRadius: 5)
                            .frame(width: 48, height: 48)
                    }

                    trackNumberOrPlaybackStatus
                        .frame(width: showsArtwork ? 28 : 40)

                    VStack(alignment: .leading, spacing: 3) {
                        song.markedTitle
                            .font(.body)
                            .lineLimit(1)

                        if !usesWideTrackColumns {
                            TrackSubtitle(song: song, text: song.artistText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if usesWideTrackColumns {
                        TrackSubtitle(song: song, text: song.artistText)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(width: detailMetrics.viewport.width * 0.25, alignment: .leading)
                        Text(song.durationText)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(primaryActionAccessibilityLabel)
            .accessibilityValue(primaryActionAccessibilityValue)
            .accessibilityIdentifier("collection-track-\(song.id)")

            Menu {
                Button("ui.metadata.edit", systemImage: "pencil", action: edit)
                Button("ui.transfer.watch", systemImage: "applewatch", action: sendToWatch)
                Button {
                    Task { await player.playNext(song) }
                } label: {
                    Label(
                        "ui.player.play_next",
                        systemImage:
                            "text.line.first.and.arrowtriangle.forward"
                    )
                }

                Button {
                    openMusicRoute(.song(song))
                } label: {
                    Label("ui.song.credits.title", systemImage: "info.circle")
                }

                Button {
                    library.toggle(song: song)
                } label: {
                    Label(
                        library.contains(song: song)
                            ? L10n.string("ui.song.unlike")
                            : L10n.string("ui.song.like"),
                        systemImage: library.contains(song: song) ? "heart.slash" : "heart"
                    )
                }

                Button {
                    showsPlaylistSheet = true
                } label: {
                    Label("ui.playlists.add_to", systemImage: "text.badge.plus")
                }

                if let onRemoveSong {
                    Divider()
                    Button("ui.playlists.remove_song", systemImage: "minus.circle", role: .destructive) {
                        onRemoveSong(song)
                    }
                }

            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .frame(width: 42, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel(L10n.format("ui.song.more_actions", song.name))
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .padding(.vertical, showsArtwork ? 4 : 11)
        .background(
            isHighlighted ? Color.accentColor.opacity(0.16)
                : isCurrentSong ? Color.primary.opacity(0.10) : .clear
        )
        .musicMatchedTransitionSource(for: .song(song))
        .accessibilityElement(children: .contain)
        .sheet(isPresented: $showsPlaylistSheet) {
            AddToPlaylistSheet(song: song)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder
    private var trackNumberOrPlaybackStatus: some View {
        if isCurrentSong {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.60), lineWidth: 1.5)

                if player.isLoading {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.caption.weight(.bold))
                }
            }
            .frame(width: showsArtwork ? 26 : 32, height: showsArtwork ? 26 : 32)
        } else {
            Text(
                (index + 1).formatted(
                    .number.locale(L10n.locale)
                )
            )
                .font(showsArtwork ? .body.weight(.semibold) : .title3)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private var usesWideTrackColumns: Bool {
        detailMetrics.usesAdaptiveHeader
            && detailMetrics.viewport.width >= 720
            && !detailMetrics.usesAccessibilityText
    }

    private var primaryActionAccessibilityLabel: String {
        L10n.format(
            "ui.accessibility.song_and_artist",
            song.accessibleName,
            song.artistText
        )
    }

    private var primaryActionAccessibilityValue: String {
        [isCurrentSong ? L10n.string("ui.player.now_playing") : nil, library.audioDetails(for: song.id)?.accessibilityText]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private func playOrPause() {
        if isCurrentSong {
            player.togglePlayback()
        } else if let onPlaySong {
            Task { await onPlaySong(song) }
        } else {
            Task { await player.play(song, in: tracks, sourceID: sourceID) }
        }
    }
}
