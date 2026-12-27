import SwiftUI

struct ServicesAndTransferView: View {
    var body: some View {
        SettingsMenuPage(title: "ui.transfer.root", spacing: 24) {
            NavigationLink { MusicServicesView() } label: {
                TransferMenuCard("ui.transfer.service", "square.grid.2x2", expanded: true)
            }
            .accessibilityIdentifier("services-music")
            NavigationLink { TransferOptionsView() } label: {
                TransferMenuCard("ui.transfer.options", "arrow.left.arrow.right", expanded: true)
            }
            .accessibilityIdentifier("services-transfer")
        }
    }
}

private struct TransferOptionsView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerStore.self) private var player
    @State private var selection = MusicImport.audio
    @State private var importing = false
    @State private var showingHistory = false
    @State private var showsWiFiTransfer = false
    @State private var showsWatchSync = false

    var body: some View {
        SettingsMenuPage(title: "ui.transfer.options") {
            Menu {
                Button("ui.local_music.import", systemImage: "doc.badge.plus") { select(.audio) }
                Button("ui.local_music.scan", systemImage: "folder") { select(.folder) }
            } label: {
                TransferMenuCard("ui.transfer.import", "folder.badge.plus")
            }.accessibilityIdentifier("transfer-import")
            Button { showsWatchSync = true } label: {
                TransferMenuCard("ui.transfer.watch", "applewatch")
            }.accessibilityIdentifier("transfer-watch")
            Button { showsWiFiTransfer = true } label: {
                TransferMenuCard("ui.transfer.wifi", "wifi")
            }.accessibilityIdentifier("transfer-wifi")
            NavigationLink { TransferHistoryView() } label: {
                TransferMenuCard("ui.transfer.history", "clock.arrow.circlepath")
            }.accessibilityIdentifier("transfer-history")
        }
        .modifier(MusicImporter(selection: $selection, importing: $importing, showingHistory: $showingHistory))
        .sheet(isPresented: $showsWiFiTransfer, onDismiss: {
            Task {
                await library.refresh()
                await player.reconcileLibrary()
            }
        }) {
            LocalMusicTransferSheet(library: library.localMusic, history: library.transfers)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showsWatchSync) { WatchOfflineSyncSheet() }
    }

    private func select(_ selection: MusicImport) {
        self.selection = selection
        importing = true
    }
}

struct SettingsMenuPage<Content: View>: View {
    let title: LocalizedStringKey
    var spacing: CGFloat = 14
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(spacing: spacing, content: content)
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, spacing)
                .padding(.bottom, 88)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct TransferMenuCard: View {
    let key: String
    let icon: String

    let expanded: Bool

    init(_ key: String, _ icon: String, expanded: Bool = false) {
        self.expanded = expanded
        self.key = key
        self.icon = icon
    }

    var body: some View {
        SettingsMenuLabel(title: L10n.string(key), systemImage: icon)
            .frame(minHeight: expanded ? 100 : 60)
            .contentShape(.rect)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
    }
}
