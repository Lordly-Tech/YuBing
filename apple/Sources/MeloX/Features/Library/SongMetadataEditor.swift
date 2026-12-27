import SwiftUI
import PhotosUI
import UIKit

struct SongMetadataEditor: View {
    let song: Song
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player
    @State private var record: LocalMusicTrack?
    @State private var online: ServiceTrack?
    @State private var writeFile = false
    private var isOnline: Bool { ServiceTrack.isRemote(song.id) }
    private var fileServer: Bool { library.network.service(for: song.id)?.kind.isFileServer == true }
    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""
    @State private var track = ""
    @State private var disc = ""
    @State private var artworkSelection: PhotosPickerItem?
    @State private var selectedArtwork: Data?
    @State private var loadingArtwork = false
    @State private var saving = false
    @State private var errorMessage: String?

    private func clean(_ value: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private var note: String {
        guard let record else { return "" }
        if !valid { return L10n.string("ui.metadata.invalid") }
        if isOnline { return L10n.string(writeFile ? "ui.metadata.remote_note" : "ui.metadata.library_note") }
        return L10n.string(record.location == nil ? "ui.metadata.note" : "ui.metadata.original_note")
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
                            ArtworkImage(url: online?.artworkURL ?? song.album?.artworkURL, cornerRadius: 10)
                                .frame(width: 72, height: 72)
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            PhotosPicker(selection: $artworkSelection, matching: .images) {
                                Label("ui.metadata.choose_artwork", systemImage: "photo")
                                    .font(.body.weight(.semibold))
                            }
                            if !isOnline {
                                Text("ui.metadata.artwork_note")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                    .accessibilityIdentifier("metadata-artwork")
                }
                Section {
                    field("ui.metadata.title", $title).accessibilityIdentifier("metadata-title")
                    field("ui.metadata.artist", $artist)
                    field("ui.metadata.album", $album)
                }
                Section {
                    field("ui.metadata.track", $track).keyboardType(.numberPad)
                    field("ui.metadata.disc", $disc).keyboardType(.numberPad)
                    if fileServer { Toggle("ui.metadata.write_server", isOn: $writeFile) }
                } footer: {
                    Text(note)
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
                        .disabled(!valid || saving || loadingArtwork || record == nil)
                        .accessibilityIdentifier("metadata-save")
                }
            }
            .interactiveDismissDisabled(saving)
            .task(id: artworkSelection) {
                guard let artworkSelection else { return }
                loadingArtwork = true
                defer { if self.artworkSelection == artworkSelection { loadingArtwork = false } }
                do {
                    let image = try await artworkSelection.loadTransferable(type: Data.self)
                    guard !Task.isCancelled else { return }
                    guard let image else { throw CocoaError(.fileReadCorruptFile) }
                    selectedArtwork = image
                } catch { if !Task.isCancelled { errorMessage = error.localizedDescription } }
            }
            .task {
                guard record == nil else { return }
                do {
                    let value: LocalMusicTrack
                    if isOnline {
                        let item = try await library.network.editingTrack(song.id)
                        online = item
                        writeFile = fileServer && item.fileRevision != nil && item.writtenToFile != false
                        value = item.editableMetadata
                    } else { value = try await library.localMusic.metadata(for: song.id) }
                    title = value.title
                    artist = value.artist ?? ""
                    album = value.album ?? ""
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
        guard var value = record, let name = clean(title), valid, !saving, !loadingArtwork else { return }
        saving = true
        defer { saving = false }
        value.title = name
        value.artist = clean(artist)
        value.album = clean(album)
        value.trackNumber = Int(track)
        value.discNumber = Int(disc)
        do {
            if let online {
                try await library.network.updateMetadata(value, original: online, artwork: selectedArtwork, writeFile: writeFile)
            } else {
                try await library.localMusic.updateMetadata(value, artwork: selectedArtwork)
            }
        } catch {
            // A later track in an album can be read-only even after this song was saved.
            errorMessage = error.localizedDescription
            if !isOnline, let current = try? await library.localMusic.metadata(for: value.id) { record = current }
        }
        if !isOnline { await library.refresh() }
        await player.reconcileLibrary()
        if errorMessage == nil { dismiss() }
    }
}
