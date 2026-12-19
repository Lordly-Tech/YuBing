import SwiftUI

struct TabLayoutSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var showsResetConfirmation = false

    var body: some View {
        List {
            Section {
                ForEach([AppPagePlacement.home, .library, .tabBar]) { placement in
                    NavigationLink {
                        NavigationPageList(placement: placement)
                    } label: {
                        Text(placement.title)
                    }
                }
            } footer: {
                Text("ui.settings.tab_layout.locations_footer")
            }

            Section {
                Button("ui.settings.tab_layout.reset", systemImage: "arrow.counterclockwise", role: .destructive) {
                    showsResetConfirmation = true
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("ui.settings.tab_layout.title")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("ui.settings.tab_layout.reset.confirmation", isPresented: $showsResetConfirmation) {
            Button("ui.settings.tab_layout.reset.action", role: .destructive) { settings.resetTabLayout() }
            Button("ui.common.cancel", role: .cancel) {}
        } message: {
            Text("ui.settings.tab_layout.reset.message")
        }
    }
}

private struct NavigationPageList: View {
    @Environment(AppSettings.self) private var settings
    let placement: AppPagePlacement

    var body: some View {
        let layout = settings.navigationLayout[placement]
        let tabs = layout.order
        List {
            Section {
                ForEach(tabs) { tab in
                    let label = Label(tab.settingsTitle, systemImage: tab.systemImage)
                    if NavigationTabLayout.isAlwaysVisible(tab, in: placement) {
                        LabeledContent { Text("ui.settings.tab_layout.always_visible") } label: { label }
                    } else {
                        Toggle(isOn: Binding(
                            get: { settings.navigationLayout[placement].visible.contains(tab) },
                            set: { settings.setTab(tab, visible: $0, in: placement) }
                        )) { label }
                    }
                }
                .onMove { source, destination in
                    var reordered = tabs
                    reordered.move(fromOffsets: source, toOffset: destination)
                    settings.navigationLayout.reorder(reordered, in: placement)
                }
            } footer: {
                Text("ui.settings.tab_layout.reorder_hint")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(placement.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
    }
}
