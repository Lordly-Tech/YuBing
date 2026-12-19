import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @Environment(PlayerStore.self) private var player

    @State private var searchText = ""
    @State private var showsResetConfirmation = false
    @State private var isResettingSettings = false

    private var visibleSections: [SettingsCatalogSection] {
        SettingsCatalog.filteredSections(matching: searchText)
    }

    private var showsReset: Bool {
        SettingsCatalog.matchesReset(searchText)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                settingsContent
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 88)
        }
        .background(
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()
        )
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("ui.settings.title")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "ui.settings.search.prompt")
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                SettingsHomeToolbarTitle()
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .accessibilityLabel("ui.common.close")
                .accessibilityHint("ui.settings.close.hint")
            }
        }
        .navigationDestination(for: SettingsRoute.self) { route in
            destination(for: route)
                .toolbar(.visible, for: .navigationBar)
        }
        .confirmationDialog(
            "ui.settings.reset.confirmation.title",
            isPresented: $showsResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("ui.settings.reset.action", role: .destructive) {
                resetPlayerSettings()
            }
            Button("ui.common.cancel", role: .cancel) {}
        } message: {
            Text("ui.settings.reset.message")
        }
    }

    @ViewBuilder
    private var settingsContent: some View {
        Group {
            ForEach(visibleSections) { section in
                SettingsHomeSectionCard(section: section)
            }

            if showsReset {
                SettingsHomeResetCard(
                    isResetting: isResettingSettings
                ) {
                    showsResetConfirmation = true
                }
            }

            if visibleSections.isEmpty && !showsReset {
                ContentUnavailableView(
                    "ui.settings.search.empty.title",
                    systemImage: "magnifyingglass",
                    description: Text("ui.settings.search.empty.description")
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
            }
        }
    }

    @ViewBuilder
    private func destination(
        for route: SettingsRoute
    ) -> some View {
        switch route {
        case .playback:
            PlaybackSettingsView()
        case .playerAppearance:
            PlayerAppearanceSettingsView()
        case .lyrics:
            LyricsSettingsView()
        case .floatingLyrics:
            FloatingLyricsSettingsView()
        case .systemPlayback:
            SystemPlaybackSettingsView()
        case .general:
            GeneralSettingsView()
        case .tabLayout:
            TabLayoutSettingsView()
        case .storage:
            LocalMusicSettingsView()
        case .about:
            AboutView()
        }
    }

    private func resetPlayerSettings() {
        guard !isResettingSettings else { return }
        isResettingSettings = true

        Task { @MainActor in
            await PlayerSettingsResetter.reset(
                settings: settings,
                player: player
            )
            isResettingSettings = false
        }
    }
}
