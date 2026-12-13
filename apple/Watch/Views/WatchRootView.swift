import SwiftUI

struct WatchRootView: View {
    @EnvironmentObject private var store: WatchLibraryStore

    var body: some View {
        NavigationStack {
            WatchMusicLibraryView()
                .alert(item: $store.alert) { alert in
                    Alert(title: Text(alert.title), message: Text(alert.message), dismissButton: .default(Text("好")))
                }
        }
    }
}

struct WatchFileRow: View {
    let item: WatchLibraryItem

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: item.kind.symbol)
                .foregroundStyle(item.kind.tint)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayName)
                    .lineLimit(1)
                Text(item.isDirectory ? item.kind.title : item.byteCount.watchFormattedFileSize)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
