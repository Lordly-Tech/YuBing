import SwiftUI

struct LocalMusicSettingsView: View {
    @Environment(PlayerStore.self) private var player
    @Environment(LyricsStore.self) private var lyrics

    var body: some View {
        LocalMusicView(player: player, lyrics: lyrics)
            .navigationTitle("ui.local_music.title")
            .navigationBarTitleDisplayMode(.inline)
    }
}
