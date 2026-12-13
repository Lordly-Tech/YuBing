import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case music
    case more

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .music: "音乐"
        case .more: "更多"
        }
    }

    var symbol: String {
        switch self {
        case .music: "music.note.list"
        case .more: "ellipsis.circle"
        }
    }
}
