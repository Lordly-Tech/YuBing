import SwiftUI

struct AboutView: View {
    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    Image("YuBingLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 72, height: 72)
                        .clipShape(Circle())
                        .accessibilityHidden(true)

                    Text("ui.app.name")
                        .font(.title2.bold())

                    Text("ui.offline.about.tagline")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            Section("ui.about.app_info.section") {
                LabeledContent("ui.about.version", value: releaseVersion)
                LabeledContent("ui.about.build", value: buildNumber)
            }

            Section {
                DeveloperCard()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            ProjectLicensesSections()
        }
        .navigationTitle("ui.common.about")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            ?? "—"
    }

    private var releaseVersion: String {
        Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? "—"
    }
}

private struct DeveloperCard: View {
    private let repository = URL(string: "https://github.com/Lordly-Tech/YuBing")!

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                identity.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                links
            }
            VStack(alignment: .leading, spacing: 12) {
                identity
                links
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .background { SettingsCardBackground() }
    }

    private var identity: some View {
        HStack(spacing: 12) {
            Image("TigerAvatar")
                .resizable()
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 14))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "tiger").font(.title3.bold())
                Text("ui.about.developer")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var links: some View {
        HStack(spacing: 10) {
            projectLink(
                "ui.about.feedback", symbol: "bubble.left.and.bubble.right",
                url: repository.appendingPathComponent("issues")
            )
            projectLink(
                "ui.about.repository", symbol: "chevron.left.forwardslash.chevron.right",
                url: repository
            )
        }
    }

    private func projectLink(_ label: LocalizedStringKey, symbol: String, url: URL) -> some View {
        Link(destination: url) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(.primary.opacity(0.07), in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}
