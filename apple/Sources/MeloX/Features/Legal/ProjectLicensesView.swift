import SwiftUI

struct ProjectLicensesView: View {
    var body: some View {
        Form {
            Section("ui.legal.section.licenses") {
                licenseLink(
                    title: "MeloX / 鱼饼",
                    license: L10n.string("ui.legal.license.gnu_gpl_v3"),
                    document: .melox
                )
                licenseLink(
                    title: "AudioStreaming 1.2.8",
                    license: L10n.string("ui.legal.license.mit"),
                    document: .audioStreaming
                )
                licenseLink(
                    title: "FFmpeg 8.1.4",
                    license: L10n.string("ui.legal.license.lgpl_v2_1"),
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
                    contribution: L10n.string(
                        "ui.legal.reference.melox"
                    ),
                    url: URL(
                        string:
                            "https://github.com/youshen2/MeloX/tree/0b5ee73a9d0adfc4e35620059c90db033efa0460"
                    )!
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

            Section("ui.legal.section.disclaimer") {
                Text("ui.legal.unofficial_disclaimer")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("ui.legal.projects_licenses.title")
        .navigationBarTitleDisplayMode(.inline)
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
    case melox
    case audioStreaming
    case ffmpeg
    case beatNet

    var id: String { rawValue }

    var title: String {
        switch self {
        case .melox:
            L10n.string("ui.legal.document.melox.title")
        case .audioStreaming:
            L10n.string("ui.legal.document.audio_streaming.title")
        case .ffmpeg:
            L10n.string("ui.legal.document.ffmpeg.title")
        case .beatNet:
            L10n.string("ui.legal.document.beatnet.title")
        }
    }

    var text: String {
        switch self {
        case .melox:
            Self.bundledText(named: "GPL-3.0", extension: "txt")
                ?? L10n.string("ui.legal.document.melox.fallback")
        case .audioStreaming:
            Self.bundledText(
                named: "AudioStreaming-LICENSE",
                extension: "txt"
            ) ?? L10n.string(
                "ui.legal.document.audio_streaming.fallback"
            )
        case .ffmpeg:
            Self.bundledText(named: "FFmpeg-LGPL", extension: "txt")
                ?? L10n.string("ui.legal.document.ffmpeg.fallback")
        case .beatNet:
            Self.bundledText(
                named: "BeatNet-NOTICE",
                extension: "md"
            ) ?? L10n.string("ui.legal.document.beatnet.fallback")
        }
    }

    var sourceURL: URL? {
        switch self {
        case .melox:
            URL(
                string:
                    "https://github.com/youshen2/MeloX/blob/0b5ee73a9d0adfc4e35620059c90db033efa0460/LICENSE"
            )
        case .audioStreaming:
            URL(
                string:
                    "https://github.com/dimitris-c/AudioStreaming/blob/4d9bb98aed4c4a3962fb31d4f7bb44c6696610de/LICENSE"
            )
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

#Preview {
    NavigationStack {
        ProjectLicensesView()
    }
}
