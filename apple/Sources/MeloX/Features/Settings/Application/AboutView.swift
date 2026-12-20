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

}
