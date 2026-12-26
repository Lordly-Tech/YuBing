import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins

struct LocalMusicTransferSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var server: LocalMusicTransferServer
    @State private var didCopyAddress = false

    init(library: LocalMusicLibrary, history: TransferHistory) {
        _server = State(initialValue: LocalMusicTransferServer(library: library, history: history))
    }

    private func qrImage(for link: String) -> Image? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(link.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return Image(decorative: cg, scale: 1)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Text("ui.local_music.wifi.instructions")
                        .font(.body)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let address = server.address {
                        VStack(spacing: 12) {
                            Text(verbatim: address)
                                .font(.system(.callout, design: .monospaced).weight(.semibold))
                                .textSelection(.enabled)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .padding(14)
                                .background(.quaternary, in: .rect(cornerRadius: 12))

                            HStack(spacing: 12) {
                                Text("ui.local_music.wifi.code").foregroundStyle(.secondary)
                                Text(verbatim: server.pairingCode)
                                    .font(.title2.monospacedDigit().bold())
                                    .tracking(3)
                                    .foregroundStyle(.tint)
                                    .textSelection(.enabled)
                            }
                            Button {
                                UIPasteboard.general.string = address
                                didCopyAddress = true
                            } label: {
                                Label(
                                    L10n.string(didCopyAddress ? "ui.local_music.wifi.copied" : "ui.local_music.wifi.copy"),
                                    systemImage: didCopyAddress ? "checkmark" : "doc.on.doc"
                                )
                            }
                            .buttonStyle(.bordered)
                            if let link = server.directLink, let qr = qrImage(for: link) {
                                qr.interpolation(.none).resizable().scaledToFit()
                                    .frame(width: 164, height: 164)
                                    .padding(20)
                                    .background(.white, in: .rect(cornerRadius: 16))
                                    .accessibilityHidden(true)
                                Text("ui.local_music.wifi.qr").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    } else if server.failed {
                        Button("ui.local_music.wifi.retry") { server.start() }
                    } else {
                        ProgressView()
                    }

                    Text(server.status)
                        .font(.caption)
                        .foregroundStyle(server.failed ? Color.red : Color.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
            }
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
