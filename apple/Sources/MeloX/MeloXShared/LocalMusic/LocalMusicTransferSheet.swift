import SwiftUI
import UIKit

struct LocalMusicTransferSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var server: LocalMusicTransferServer
    @State private var didCopyAddress = false

    init(library: LocalMusicLibrary, history: TransferHistory) {
        _server = State(initialValue: LocalMusicTransferServer(library: library, history: history))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "wifi")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(.tint)
                    .padding(.top, 20)

                Text("ui.local_music.wifi.instructions")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let address = server.address {
                    VStack(spacing: 12) {
                        Text(address)
                            .font(.system(.callout, design: .monospaced).weight(.semibold))
                            .textSelection(.enabled)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(14)
                            .background(.quaternary, in: .rect(cornerRadius: 12))

                        Button {
                            UIPasteboard.general.string = address
                            didCopyAddress = true
                        } label: {
                            Label(
                                didCopyAddress ? "ui.local_music.wifi.copied" : "ui.local_music.wifi.copy",
                                systemImage: didCopyAddress ? "checkmark" : "doc.on.doc"
                            )
                        }
                        .buttonStyle(.bordered)
                    }
                } else {
                    ProgressView()
                    if !server.status.isEmpty {
                        Text(server.status)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }

                Text(server.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .navigationTitle("ui.local_music.wifi.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("ui.common.done") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $server.showsHistory) { TransferHistoryView() }
        }
        .task { server.start() }
        .onDisappear { server.stop() }
    }
}
