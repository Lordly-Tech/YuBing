import SwiftUI
import UIKit

struct LyricsShareSheet: View {
    let payload: LyricSharePayload
    let artwork: UIImage?
    let onComplete: (Bool) -> Void

    var body: some View {
        SystemShareSheet(
            activityItems: activityItems,
            onComplete: onComplete
        )
    }

    private var activityItems: [Any] {
        [LocalLyricActivityItemSource(payload: payload)]
    }
}

private final class LocalLyricActivityItemSource: NSObject, UIActivityItemSource {
    let payload: LyricSharePayload

    init(payload: LyricSharePayload) {
        self.payload = payload
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        payload.originalLyricsText
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        itemForActivityType activityType: UIActivity.ActivityType?
    ) -> Any? {
        "\(payload.subject)\n\n\(payload.originalLyricsText)"
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        subjectForActivityType activityType: UIActivity.ActivityType?
    ) -> String {
        payload.subject
    }
}
