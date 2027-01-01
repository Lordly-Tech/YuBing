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
        }
        .accessibilityElement(children: .combine)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background { SettingsCardBackground() }
    }
}

private struct PrivacyPolicyView: View {
    @Environment(\.locale) private var locale
    private let sections = ["library", "servers", "wifi", "devices", "removal", "website", "contact"]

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
