import SwiftUI
import UIKit

@MainActor
private enum ArtworkImages {
    static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 36 * 1024 * 1024
        return cache
    }()

    static func image(for url: URL) async -> UIImage? {
        let key = url.path as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let bytes = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
        guard !Task.isCancelled, let bytes, let image = UIImage(data: bytes) else { return nil }
        cache.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height * 4))
        return image
    }
}

struct ArtworkView: View {
    @Environment(LibraryStore.self) private var library
    let track: LocalTrack?
    var radius: CGFloat = 8
    var onImage: ((UIImage?) -> Void)? = nil
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { frame in
            let size = frame.size
            ZStack {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Rectangle().fill(LinearGradient(colors: [Color(red: 0.31, green: 0.32, blue: 0.44),
                        Color(red: 0.18, green: 0.22, blue: 0.34)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "music.note")
                        .font(.system(size: min(size.width, size.height) * 0.25, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(.rect(cornerRadius: radius))
        }
        .accessibilityHidden(true)
        .task(id: track?.artworkKey) {
            image = nil
            onImage?(nil)
            guard let key = track?.artworkKey else { return }
            let result = await ArtworkImages.image(for: library.paths.artworkURL(key))
            guard !Task.isCancelled else { return }
            image = result
            onImage?(result)
        }
    }
}

struct PlayerTones {
    var main: Color
    var secondary: Color
    static let fallback = Self(main: Color(red: 0.31, green: 0.26, blue: 0.49), secondary: Color(red: 0.18, green: 0.40, blue: 0.50))

    static func from(_ image: UIImage?) -> Self {
        guard let image = image?.cgImage else { return fallback }
        let size = 6
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        let rendered = bytes.withUnsafeMutableBytes { storage in
            guard let context = CGContext(data: storage.baseAddress, width: size, height: size, bitsPerComponent: 8,
                bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        guard rendered else { return fallback }
        func tone(_ range: Range<Int>) -> Color {
            var r = 0.0, g = 0.0, b = 0.0
            for index in range {
                r += Double(bytes[index * 4]); g += Double(bytes[index * 4 + 1]); b += Double(bytes[index * 4 + 2])
            }
            let normalized = Double(range.count) * 255
            let average = (r + g + b) / (3 * normalized)
            func channel(_ value: Double) -> Double { min(0.61, max(0.09, average * 0.53 + (value / normalized - average) * 0.92 + 0.08)) }
            return Color(red: channel(r), green: channel(g), blue: channel(b))
        }
        return Self(main: tone(0..<(size * size / 2)), secondary: tone((size * size / 2)..<(size * size)))
    }
}

struct PlayerBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let field: FlowingLightMotionField
    let tones: PlayerTones
    let animated: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 16, paused: reduceMotion || !animated)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate / 8
            ZStack {
                Color(red: 0.075, green: 0.078, blue: 0.115)
                RadialGradient(colors: [tones.main, .clear], center: center(0, phase: phase), startRadius: 20, endRadius: 580)
                RadialGradient(colors: [tones.secondary.opacity(0.85), .clear], center: center(2, phase: phase), startRadius: 20, endRadius: 490)
                LinearGradient(colors: [.black.opacity(0.11), .black.opacity(0.05), .black.opacity(0.54)], startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func center(_ channel: Int, phase: Double) -> UnitPoint {
        let x = channel == 0 ? 0.12 : 0.88
        let y = channel == 0 ? 0.18 : 0.57
        if reduceMotion { return UnitPoint(x: x, y: y) }
        return UnitPoint(x: x + field.value(at: phase, channel: channel) * 0.30,
                         y: y + field.value(at: phase, channel: channel + 1) * 0.28)
    }
}
