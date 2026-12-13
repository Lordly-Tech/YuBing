import SwiftUI
import UIKit

struct ArtworkImage: View {
    let url: URL?
    var cornerRadius: CGFloat = 10
    var aspectRatio: CGFloat = 1

    var body: some View {
        GeometryReader { proxy in
            LocalArtworkView(url: url) {
                ZStack {
                    Color.secondary.opacity(0.12)
                    Image(systemName: "music.note")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .clipShape(.rect(cornerRadius: cornerRadius))
        .accessibilityHidden(true)
    }
}

struct LocalArtworkView<Placeholder: View>: View {
    let url: URL?
    @ViewBuilder let placeholder: () -> Placeholder
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @State private var loaded: Loaded?

    private struct Loaded {
        let url: URL
        let image: UIImage
    }

    var body: some View {
        Group {
            if let loaded, loaded.url == url {
                Image(uiImage: loaded.image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url else { loaded = nil; return }
            guard let data = try? await ArtworkDataLoader.data(from: url, preferredPixelSize: 1_024),
                  !Task.isCancelled, let image = UIImage(data: data)
            else { return }
            withAnimation(accessibilityReduceMotion ? nil : .easeOut(duration: 0.18)) {
                loaded = Loaded(url: url, image: image)
            }
        }
    }
}
