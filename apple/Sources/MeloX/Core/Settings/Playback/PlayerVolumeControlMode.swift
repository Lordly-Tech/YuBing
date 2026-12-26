import Foundation

enum PlayerVolumeControlMode: String, CaseIterable, Identifiable {
    case hidden
    case independent
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hidden: L10n.string("ui.settings.volume_control.hidden")
        case .independent: L10n.string("ui.settings.volume_control.independent")
        case .system: L10n.string("ui.settings.volume_control.system")
        }
    }
}
