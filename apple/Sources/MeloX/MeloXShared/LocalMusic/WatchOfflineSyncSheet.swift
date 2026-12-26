import SwiftUI

struct WatchOfflineSyncSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var library
    @Environment(PhoneWatchSyncService.self) private var watchSync
    @State private var selectedIDs = Set<Int>()
    @State private var showingHistory = false
    @State private var query = ""

    private var songs: [Song] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return library.songs }
        return library.songs.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed)
                || $0.artistText.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(songs) { song in
                        Button {
                            if selectedIDs.contains(song.id) {
                                selectedIDs.remove(song.id)
                            } else {
                                selectedIDs.insert(song.id)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(song.name)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(song.artistText.isEmpty ? L10n.string("ui.metadata.unknown_artist") : song.artistText)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: selectedIDs.contains(song.id)
                                      ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(
                                        selectedIDs.contains(song.id) ? Color.accentColor : Color.secondary
                                    )
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    HStack {
                        Text(L10n.string("ui.transfer.choose"))
                        Spacer()
                        Button(songs.allSatisfy { selectedIDs.contains($0.id) } ? L10n.string("ui.batch.none") : L10n.string("ui.batch.all")) {
                            if songs.allSatisfy({ selectedIDs.contains($0.id) }) {
                                selectedIDs.subtract(Set(songs.map(\.id)))
                            } else {
                                selectedIDs.formUnion(songs.map(\.id))
                            }
                        }
                        .textCase(nil)
                    }
                } footer: {
                    Text(L10n.string("ui.transfer.explain"))
                }
            }
            .navigationDestination(isPresented: $showingHistory) { TransferHistoryView() }
            .navigationTitle(L10n.string("ui.transfer.watch"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: L10n.string("ui.transfer.search"))
            .safeAreaInset(edge: .bottom) {
                Button {
                    watchSync.syncOffline(trackIDs: library.songs
                        .filter { selectedIDs.contains($0.id) }
                        .map(\.id))
                    selectedIDs.removeAll()
                    showingHistory = true
                } label: {
                    Label(L10n.format("ui.transfer.sync", selectedIDs.count), systemImage: "applewatch")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.accentColor)
                .disabled(selectedIDs.isEmpty)
                .padding()
                .background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("ui.common.cancel") { dismiss() }
                }
            }
        }
    }
}
