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
                NavigationLink("ui.privacy.title") { PrivacyPolicyView() }
                    .accessibilityIdentifier("about-privacy")
            }

            Section {
                DeveloperCard()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            Section {
                ContactLink()
                Link(destination: URL(string: "https://github.com/Lordly-Tech/YuBing/issues")!) {
                    HStack {
                        Text("ui.about.feedback").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.right").accessibilityHidden(true)
                    }
                }
                .accessibilityIdentifier("about-feedback")
            }

            ProjectLicensesSections()

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("ui.legal.disclaimer.use")
                    Text("ui.legal.disclaimer.rights")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .textSelection(.enabled)
            } header: {
                Text("ui.legal.disclaimer.title")
            } footer: {
                Text("ui.legal.copyright")
            }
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

private struct ContactLink: View {
    var body: some View {
        Link(destination: URL(string: "mailto:2833127269@qq.com")!) {
            HStack {
                Text("ui.about.contact").foregroundStyle(.primary)
                Spacer()
                Image(systemName: "envelope").accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("about-email")
    }
}

private struct DeveloperCard: View {
    var body: some View {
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
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Link(destination: URL(string: "https://qm.qq.com/q/SaStsg7gyW")!) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 44, height: 44)
                    .background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("ui.about.chat"))
            .accessibilityIdentifier("about-chat")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background { SettingsCardBackground() }
    }
}

private struct PrivacyPolicyView: View {
    @Environment(\.locale) private var locale
    private let sections = ["library", "servers", "wifi", "devices", "purchase", "removal", "website", "contact"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("ui.privacy.date").font(.subheadline).foregroundStyle(.secondary)
                Text("ui.privacy.intro")
                ForEach(sections, id: \.self) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: L10n.string("ui.privacy.\(section).title", locale: locale))
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Text(verbatim: L10n.string("ui.privacy.\(section).body", locale: locale))
                    }
                }
                ContactLink()
                    .padding(.horizontal, 18)
                    .frame(minHeight: 48)
                    .background { SettingsCardBackground() }
            }
            .lineSpacing(5)
            .textSelection(.enabled)
            .frame(maxWidth: 640, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("ui.privacy.title")
        .navigationBarTitleDisplayMode(.inline)
    }
}
