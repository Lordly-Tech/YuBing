import SwiftUI

protocol MarkedMusicTitle {
    var name: String { get }
    var mark: Int? { get }
}

extension Song: MarkedMusicTitle {}
extension Album: MarkedMusicTitle {}

extension MarkedMusicTitle {
    var isExplicit: Bool { (mark ?? 0) & (1 << 20) != 0 }

    // String-only media cards and headers use the Unicode squared E.
    var markedName: String { isExplicit ? "🅴 " + name : name }

    var accessibleName: String {
        isExplicit ? name + " · " + L10n.string("ui.metadata.explicit") : name
    }

    var markedTitle: Text {
        guard isExplicit else { return Text(verbatim: name) }
        let badge = Image(systemName: "e.square.fill")
        return Text("\(badge) \(name)").accessibilityLabel(Text(verbatim: accessibleName))
    }
}
