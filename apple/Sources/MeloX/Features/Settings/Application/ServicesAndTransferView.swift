import SwiftUI

struct ServicesAndTransferView: View {
    var body: some View {
        SettingsMenuPage(title: "ui.transfer.root") {
            Button {} label: { TransferMenuCard("ui.transfer.service", "square.grid.2x2") }
                .disabled(true)
                .opacity(0.6)
                .accessibilityIdentifier("services-placeholder")
            NavigationLink { TransferOptionsView() } label: {
                TransferMenuCard("ui.transfer.options", "arrow.left.arrow.right")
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

private struct SettingsMenuPage<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(spacing: 14, content: content)
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, 14)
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

    init(_ key: String, _ icon: String) {
        self.key = key
        self.icon = icon
    }

    var body: some View {
        SettingsMenuLabel(title: L10n.string(key), systemImage: icon,
                          status: key == "ui.transfer.service" ? L10n.string("ui.transfer.service.subtitle") : nil)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
    }
}
