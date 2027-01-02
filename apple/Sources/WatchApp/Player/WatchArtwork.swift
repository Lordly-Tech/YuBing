import SwiftUI
import UIKit

// Use the upstream image phases and layout for covers stored in the watch sandbox.
struct WatchArtwork<Content: View>: View {
    let url: URL?
    @ViewBuilder let content: (AsyncImagePhase) -> Content
    @State private var loaded: URL?
    @State private var phase = AsyncImagePhase.empty

    var body: some View {
        ZStack { content(loaded == url ? phase : .empty) }
            .task(id: url) {
                guard let url, url.isFileURL else { loaded = nil; phase = .empty; return }
                guard loaded != url else { return }
                let data = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
                guard !Task.isCancelled else { return }
                loaded = url
                if let data, let image = UIImage(data: data) {
                    phase = .success(Image(uiImage: image))
                } else { phase = .empty }
            }
    }
}
