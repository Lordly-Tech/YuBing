import SwiftUI

struct LyricsSettingsView: View {
    var body: some View {
        Form {
            Section {
                NavigationLink {
                    LyricsAppearanceSettingsView()
                } label: {
                    Label("ui.settings.lyrics.appearance.title", systemImage: "textformat.size")
                }

                NavigationLink {
                    LyricsContentSettingsView()
                } label: {
                    Label("ui.settings.lyrics.content.title", systemImage: "character.book.closed")
                }

                NavigationLink {
                    LyricsInteractionSettingsView()
                } label: {
                    Label("ui.settings.lyrics.interaction.title", systemImage: "hand.tap")
                }

                NavigationLink {
                    LyricsAnimationSettingsView()
                } label: {
                    Label("ui.settings.lyrics.animation.title", systemImage: "sparkles")
                }

                NavigationLink {
                    FloatingLyricsSettingsView()
                } label: {
                    Label("ui.settings.catalog.floating.title", systemImage: "pip")
                }
            } header: {
                Text("ui.settings.lyrics.section.portrait")
            }
        }
        .navigationTitle("ui.settings.lyrics.title")
        .navigationBarTitleDisplayMode(.inline)
    }
}
