import SwiftUI
import PhotosUI
import UIKit

struct SongMetadataEditor: View {
    let song: Song
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player
    @State private var record: LocalMusicTrack?
    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""
    @State private var albumArtist = ""
    @State private var track = ""
    @State private var disc = ""
    @State private var artworkSelection: PhotosPickerItem?
    @State private var selectedArtwork: Data?
    @State private var saving = false
    @State private var errorMessage: String?

    private func clean(_ value: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private var valid: Bool {
        clean(title) != nil && [track, disc].allSatisfy { $0.isEmpty || (Int($0) ?? 0) > 0 }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("ui.metadata.artwork") {
                    HStack(spacing: 14) {
                        if let selectedArtwork, let image = UIImage(data: selectedArtwork) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 72, height: 72)
                                .clipShape(.rect(cornerRadius: 10))
                        } else {
                            ArtworkImage(url: song.album?.artworkURL, cornerRadius: 10)
                                .frame(width: 72, height: 72)
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            PhotosPicker(selection: $artworkSelection, matching: .images) {
                                Label("ui.metadata.choose_artwork", systemImage: "photo")
                                    .font(.body.weight(.semibold))
                            }
                            Text("ui.metadata.artwork_note")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 3)
                    .accessibilityIdentifier("metadata-artwork")
                }
                Section {
                    field("ui.metadata.title", $title).accessibilityIdentifier("metadata-title")
                    field("ui.metadata.artist", $artist)
                    field("ui.metadata.album", $album)
                    field("ui.metadata.album_artist", $albumArtist)
                }
                Section {
                    field("ui.metadata.track", $track).keyboardType(.numberPad)
                    field("ui.metadata.disc", $disc).keyboardType(.numberPad)
                } footer: {
                    Text(L10n.string(valid || record == nil ? "ui.metadata.note" : "ui.metadata.invalid"))
                }
            }
            .disabled(record == nil || saving)
            .overlay { if record == nil || saving { ProgressView() } }
            .navigationTitle("ui.metadata.edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("ui.common.cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("ui.metadata.save") { Task { await save() } }
                        .disabled(!valid || saving || record == nil)
                        .accessibilityIdentifier("metadata-save")
                }
            }
            .interactiveDismissDisabled(saving)
            .task(id: artworkSelection) {
                guard let artworkSelection else { return }
                do { selectedArtwork = try await artworkSelection.loadTransferable(type: Data.self) }
                catch { errorMessage = error.localizedDescription }
            }
            .task {
                guard record == nil else { return }
                do {
                    let value = try await library.localMusic.metadata(for: song.id)
                    title = value.title
                    artist = value.artist ?? ""
                    album = value.album ?? ""
                    albumArtist = value.albumArtist ?? ""
                    track = value.trackNumber.map(String.init) ?? ""
                    disc = value.discNumber.map(String.init) ?? ""
                    record = value
                } catch { errorMessage = error.localizedDescription }
            }
            .alert("ui.error.operation_failed.title", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) { Button("ui.common.ok") { if record == nil { dismiss() } } } message: { Text(errorMessage ?? "") }
        }
    }

    private func field(_ label: LocalizedStringKey, _ text: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField(label, text: text).multilineTextAlignment(.trailing).autocorrectionDisabled()
        }
    }

    private func save() async {
        guard var value = record, let name = clean(title), valid, !saving else { return }
        saving = true
        defer { saving = false }
        value.title = name
        value.artist = clean(artist)
        value.album = clean(album)
        value.albumArtist = clean(albumArtist)
        value.trackNumber = Int(track)
        value.discNumber = Int(disc)
        do {
            try await library.localMusic.updateMetadata(value)
            if let selectedArtwork {
                try await library.localMusic.updateArtwork(selectedArtwork, for: value.id)
            }
            await library.refresh()
            await player.reconcileLibrary()
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}
