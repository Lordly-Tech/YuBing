import SwiftUI

struct WatchOfflineSyncSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var library
    @Environment(PhoneWatchSyncService.self) private var watchSync
    @State private var selectedIDs = Set<Int>()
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
                                    Text(song.artistText.isEmpty ? "未知艺术家" : song.artistText)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: selectedIDs.contains(song.id)
                                      ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(
                                        selectedIDs.contains(song.id) ? Color.red : Color.secondary
                                    )
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    HStack {
                        Text("选择要存入手表的歌曲")
                        Spacer()
                        Button(songs.allSatisfy { selectedIDs.contains($0.id) } ? "取消全选" : "全选") {
                            if songs.allSatisfy({ selectedIDs.contains($0.id) }) {
                                selectedIDs.subtract(Set(songs.map(\.id)))
                            } else {
                                selectedIDs.formUnion(songs.map(\.id))
                            }
                        }
                        .textCase(nil)
                    }
                } footer: {
                    Text("手表将保存可独立播放的音频副本和本地歌词。同步需要 iPhone 与 Apple Watch 可连接。")
                }
            }
            .navigationTitle("Apple Watch 离线音乐")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "搜索歌曲或歌手")
            .safeAreaInset(edge: .bottom) {
                Button {
                    watchSync.syncOffline(trackIDs: library.songs
                        .filter { selectedIDs.contains($0.id) }
                        .map(\.id))
                    dismiss()
                } label: {
                    Label("同步 \(selectedIDs.count) 首歌曲", systemImage: "applewatch")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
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
