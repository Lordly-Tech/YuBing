import Foundation

enum LyricsStyle: String {
    case appleMusic

    var title: String { L10n.string("ui.settings.lyrics.style.apple_music") }
    var description: String { L10n.string("ui.settings.lyrics.style.apple_music.detail") }
}
