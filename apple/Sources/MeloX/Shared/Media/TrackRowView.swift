import SwiftUI

struct TrackRowView: View {
    @Environment(\.openMusicRoute) private var openMusicRoute
    @Environment(PlayerStore.self) private var player
    @Environment(LibraryStore.self) private var library

    let song: Song
    var index: Int?
    var showsArtwork = false
    var secondaryMetadata: String?

    var onImportLyrics: (() -> Void)?
    var onRemove: (() -> Void)?

    @State private var showsPlaylistSheet = false

    var body: some View {
        HStack(spacing: 12) {
            if showsArtwork {
                ArtworkImage(url: song.album?.artworkURL(dimension: 160), cornerRadius: 6)
                    .frame(width: 44, height: 44)
            }
            if let index {
                Text(
                    (index + 1).formatted(
                        .number.locale(L10n.locale)
                    )
                )
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 26, alignment: .trailing)
            }

            VStack(alignment: .leading, spacing: 3) {
                song.markedTitle
                    .font(.body)
                    .lineLimit(1)
                TrackSubtitle(song: song, text: subtitleText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if song.durationMS > 0 {
                Text(song.durationText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
        .musicMatchedTransitionSource(for: .song(song))
        .contextMenu {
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
                showsPlaylistSheet = true
            } label: {
                Label("ui.playlists.add_to", systemImage: "text.badge.plus")
            }

            Button {
                library.toggle(song: song)
            } label: {
                Label(favoriteActionTitle, systemImage: favoriteActionSystemImage)
            }

            Button {
                openMusicRoute(.song(song))
            } label: {
                Label("ui.song.credits.title", systemImage: "info.circle")
            }

            if let onImportLyrics {
                Button("ui.local_music.import_lyrics", systemImage: "text.bubble", action: onImportLyrics)
            }
            if let onRemove {
                Button("ui.local_music.remove", systemImage: "trash", role: .destructive, action: onRemove)
            }
        }
        .sheet(isPresented: $showsPlaylistSheet) {
            AddToPlaylistSheet(song: song)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityAction(named: L10n.string("ui.song.view_information")) {
            openMusicRoute(.song(song))
        }
        .accessibilityAction(named: L10n.string("ui.player.play_next")) {
            Task { await player.playNext(song) }
        }
        .accessibilityAction(named: L10n.string("ui.playlists.add_to")) {
            showsPlaylistSheet = true
        }
        .accessibilityAction(named: favoriteActionTitle) { library.toggle(song: song) }
    }

    private var favoriteActionTitle: String {
        library.contains(song: song)
            ? L10n.string("ui.song.unlike")
            : L10n.string("ui.song.like")
    }

    private var subtitleText: String {
        [song.artistText, secondaryMetadata ?? song.album?.name]
            .compactMap { value in
                guard let value else { return nil }
                let normalized = value.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                return normalized.isEmpty ? nil : normalized
            }
            .joined(separator: " - ")
    }

    private var accessibilityText: String {
        var parts = [
            subtitleText.isEmpty
                ? song.name
                : L10n.format(
                    "ui.accessibility.track_title_and_subtitle",
                    song.name,
                    subtitleText
                )
        ]
        if let details = library.audioDetails(for: song.id) {
            parts.append(details.accessibilityText)
        }
        return parts.joined(separator: ", ")
    }

    private var favoriteActionSystemImage: String {
        library.contains(song: song) ? "heart.slash" : "heart"
    }
}
