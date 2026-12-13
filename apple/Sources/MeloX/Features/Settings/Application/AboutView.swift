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

            Section("ui.about.melox.section") {
                Text("ui.offline.about.source_description")
                Link("MeloX", destination: URL(string: "https://melox.luoxe.cn/")!)
                Link("ui.offline.about.melox_source", destination: URL(string: "https://github.com/youshen2/MeloX")!)
                Link(
                    "ui.offline.about.yubing_source",
                    destination: yuBingSourceURL
                )
            }

            Section {
                NavigationLink {
                    ProjectLicensesView()
                } label: {
                    Label("ui.about.licenses", systemImage: "doc.text")
                }
            } header: {
                Text("ui.about.open_source.section")
            } footer: {
                Text("ui.about.open_source.footer")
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

    private var yuBingSourceURL: URL {
        let repositoryURL = URL(
            string: "https://github.com/Lordly-Tech/YuBing"
        )!
        guard let revision = Bundle.main.object(
            forInfoDictionaryKey: "YuBingSourceRevision"
        ) as? String,
              revision.range(
                of: "^[0-9a-fA-F]{40}$",
                options: .regularExpression
              ) != nil else {
            return repositoryURL
        }
        return URL(
            string:
                "https://github.com/Lordly-Tech/YuBing/tree/\(revision)"
        ) ?? repositoryURL
    }
}
