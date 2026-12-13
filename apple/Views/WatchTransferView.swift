#if os(iOS)
import SwiftUI

struct WatchTransferView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var transfer: WatchTransferService
    @State private var selectedPaths: Set<String> = []
    @State private var query = ""

    private var compatibleItems: [LibraryItem] {
        store.items
            .filter { $0.kind == .music }
            .filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
            .sorted(by: .date)
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: transfer.isPaired && transfer.isWatchAppInstalled ? "applewatch.radiowaves.left.and.right" : "applewatch.slash")
                        .font(.title2)
                        .foregroundStyle(transfer.isPaired && transfer.isWatchAppInstalled ? .green : .secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(AppLocalization.string(transfer.lastStatus))
                            .font(.headline)
                        Text("传输会在后台完成，文件随后可在手表上离线使用。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let progress = transfer.overallProgress {
                            ProgressView(value: progress)
                                .tint(.cyan)
                            Text("\(transfer.activeTransferTitle ?? AppLocalization.string("正在传输")) · \(Int(progress * 100))%")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Section("选择要传输的文件") {
                if compatibleItems.isEmpty {
                    ContentUnavailableView(
                        "没有兼容文件",
                        systemImage: "applewatch",
                        description: Text("从文件导入音乐后，可将歌曲传到手表。")
                    )
                } else {
                    ForEach(compatibleItems) { item in
                        Button {
                            if selectedPaths.contains(item.relativePath) {
                                selectedPaths.remove(item.relativePath)
                            } else {
                                selectedPaths.insert(item.relativePath)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: selectedPaths.contains(item.relativePath) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedPaths.contains(item.relativePath) ? .blue : .secondary)
                                LibraryItemRow(item: item)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if transfer.watchItems.contains(where: { $0.kind == LibraryKind.music.rawValue }) {
                Section("手表上的资料库") {
                    ForEach(transfer.watchItems.filter { $0.kind == LibraryKind.music.rawValue }) { item in
                        HStack {
                            Image(systemName: symbol(for: item.kind))
                                .foregroundStyle(.secondary)
                            Text(item.name)
                                .lineLimit(1)
                            Spacer()
                            Text(item.byteCount.formattedFileSize)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("传到 Watch")
        .searchable(text: $query, prompt: "搜索兼容文件")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    transferSelectedItems()
                } label: {
                    Label(transferButtonTitle, systemImage: "applewatch.radiowaves.left.and.right")
                }
                .disabled(!canTransferSelectedItems)
            }
        }
    }

    private var canTransferSelectedItems: Bool {
        !selectedPaths.isEmpty && transfer.isPaired && transfer.isWatchAppInstalled
    }

    private func transferSelectedItems() {
        transfer.send(store.items.filter { selectedPaths.contains($0.relativePath) })
        selectedPaths.removeAll()
    }

    private func symbol(for rawKind: String) -> String {
        LibraryKind(rawValue: rawKind)?.symbol ?? "doc"
    }

    private var transferButtonTitle: String {
        if selectedPaths.isEmpty { return AppLocalization.string("选择文件") }
        return "\(AppLocalization.string("传输")) \(selectedPaths.count) \(AppLocalization.string("个文件"))"
    }
}
#endif
