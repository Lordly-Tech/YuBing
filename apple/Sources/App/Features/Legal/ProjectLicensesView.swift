import SwiftUI

struct ProjectLicensesSections: View {
    var body: some View {
        Group {
            Section("ui.legal.section.licenses") {
                licenseLink(
                    title: "鱼饼",
                    license: L10n.string("ui.legal.license.gnu_gpl_v3"),
                    document: .gpl
                )
                licenseLink(
                    title: "AudioStreaming 1.2.8",
                    license: L10n.string("ui.legal.license.mit"),
                    document: .audioStreaming
                )
                licenseLink(
                    title: "SFBAudioEngine",
                    license: L10n.string("ui.legal.license.mit"),
                    document: .sfbAudioEngine
                )
                licenseLink(
                    title: "AMSMB2 / libsmb2",
                    license: "GNU LGPL 2.1",
                    document: .smb
                )
                licenseLink(
                    title: "FFmpeg 8.1.4",
                    license: L10n.string("ui.legal.license.gpl_v2_plus"),
                    document: .ffmpeg
                )
                licenseLink(
                    title: "BeatNet Core ML model",
                    license: L10n.string("ui.legal.license.cc_by"),
                    document: .beatNet
                )
            }

            Section {
                projectLink(
                    name: "youshen2/MeloX",
                     contribution: L10n.string("ui.legal.reference.upstream"),
                    url: URL(string: "https://github.com/youshen2/MeloX")!
                )
                projectLink(
                    name: "dimitris-c/AudioStreaming",
                    contribution: L10n.string(
                        "ui.legal.reference.audio_streaming"
                    ),
                    url: URL(
                        string:
                            "https://github.com/dimitris-c/AudioStreaming/tree/4d9bb98aed4c4a3962fb31d4f7bb44c6696610de"
                    )!
                )
                projectLink(
                    name: "FFmpeg",
                    contribution: L10n.string(
                        "ui.legal.reference.ffmpeg"
                    ),
                    url: URL(
                        string: "https://ffmpeg.org/releases/ffmpeg-8.1.4.tar.xz"
                    )!
                )
                projectLink(
                    name: "mjhydri/BeatNet",
                    contribution: L10n.string("ui.legal.reference.beatnet"),
                    url: URL(string: "https://github.com/mjhydri/BeatNet")!
                )
                projectLink(
                    name: "jayfunc/BetterLyrics",
                    contribution: L10n.string(
                        "ui.legal.reference.better_lyrics"
                    ),
                    url: URL(
                        string: "https://github.com/jayfunc/BetterLyrics"
                    )!
                )
                projectLink(
                    name: "WXRIW/Lyricify-Lyrics-Helper",
                    contribution: L10n.string(
                        "ui.legal.reference.lyricify"
                    ),
                    url: URL(
                        string:
                            "https://github.com/WXRIW/Lyricify-Lyrics-Helper"
                    )!
                )
            } header: {
                Text("ui.legal.section.references")
            } footer: {
                Text("ui.legal.references.footer")
            }
        }
    }

    private func licenseLink(
        title: String,
        license: String,
        document: LegalDocument
    ) -> some View {
        NavigationLink {
            LegalDocumentView(document: document)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                Text(license)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func projectLink(
        name: String,
        contribution: String,
        url: URL
    ) -> some View {
        Link(destination: url) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .foregroundStyle(.primary)
                    Text(contribution)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
    }
}

enum LegalDocument: String, Identifiable {
    case gpl
    case audioStreaming
    case sfbAudioEngine
    case smb
    case ffmpeg
    case beatNet

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gpl:
            L10n.string("ui.legal.document.gpl.title")
        case .audioStreaming:
            L10n.string("ui.legal.document.audio_streaming.title")
        case .sfbAudioEngine:
            "SFBAudioEngine · MIT"
        case .smb:
            "AMSMB2 / libsmb2 · LGPL 2.1"
        case .ffmpeg:
            L10n.string("ui.legal.document.ffmpeg.title")
        case .beatNet:
            L10n.string("ui.legal.document.beatnet.title")
        }
    }

    var text: String {
        switch self {
        case .gpl:
            Self.bundledText(named: "GPL-3.0", extension: "txt")
                ?? L10n.string("ui.legal.document.gpl.fallback")
        case .audioStreaming:
            Self.bundledText(
                named: "AudioStreaming-LICENSE",
                extension: "txt"
            ) ?? L10n.string(
                "ui.legal.document.audio_streaming.fallback"
            )
        case .sfbAudioEngine:
            Self.bundledText(named: "SFBAudioEngine-LICENSE", extension: "txt") ?? title
        case .smb:
            Self.bundledText(named: "FFmpeg-LGPL", extension: "txt") ?? title
        case .ffmpeg:
            Self.ffmpegText
        case .beatNet:
            Self.bundledText(
                named: "BeatNet-NOTICE",
                extension: "md"
            ) ?? L10n.string("ui.legal.document.beatnet.fallback")
        }
    }

    private static var ffmpegText: String {
        let text = [
            bundledText(named: "FFmpeg-GPLv2", extension: "txt"),
            bundledText(named: "FFmpeg-LGPL", extension: "txt"),
        ]
        .compactMap { $0 }
        .joined(separator: "\n\n")
        return text.isEmpty ? L10n.string("ui.legal.document.ffmpeg.fallback") : text
    }

    var sourceURL: URL? {
        switch self {
        case .gpl:
            URL(string: "https://github.com/Lordly-Tech/YuBing/blob/main/LICENSE")
        case .audioStreaming:
            URL(
                string:
                    "https://github.com/dimitris-c/AudioStreaming/blob/4d9bb98aed4c4a3962fb31d4f7bb44c6696610de/LICENSE"
            )
        case .sfbAudioEngine:
            URL(string: "https://github.com/sbooth/SFBAudioEngine/blob/41196de9db8332562be32f9fec216f1760e09407/LICENSE.txt")
        case .smb:
            URL(string: "https://github.com/Lordly-Tech/YuBing/blob/main/THIRD_PARTY.md#amsmb2")
        case .ffmpeg:
            URL(string: "https://ffmpeg.org/legal.html")
        case .beatNet:
            URL(string: "https://creativecommons.org/licenses/by/4.0/")
        }
    }

    private static func bundledText(
        named name: String,
        extension fileExtension: String
    ) -> String? {
        let candidateURLs = [
            Bundle.main.url(
                forResource: name,
                withExtension: fileExtension
            ),
            Bundle.main.url(
                forResource: name,
                withExtension: fileExtension,
                subdirectory: "Models/BeatNet"
            ),
            Bundle.main.url(
                forResource: name,
                withExtension: fileExtension,
                subdirectory: "Resources/Models/BeatNet"
            ),
        ]
        guard let url = candidateURLs.compactMap({ $0 }).first else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}

struct LegalDocumentView: View {
    let document: LegalDocument

    var body: some View {
        ScrollView {
            Text(document.text)
                .font(.body)
                .textSelection(.enabled)
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding()
        }
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let sourceURL = document.sourceURL {
                ToolbarItem(placement: .primaryAction) {
                    Link(destination: sourceURL) {
                        Label(
                            "ui.legal.view_source",
                            systemImage: "arrow.up.right"
                        )
                    }
                }
            }
        }
    }
}
