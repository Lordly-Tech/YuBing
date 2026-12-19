import CoreGraphics
import CoreImage
import Foundation

@MainActor
final class FloatingLyricsArtworkLoader {
    private(set) var image: CGImage?

    private var selectedSongID: Int?
    private var selectedURL: URL?
    private var loadTask: Task<Void, Never>?
    private let context = CIContext(options: [.cacheIntermediates: false])

    func loadIfNeeded(
        songID: Int?,
        url: URL?,
        onImageLoaded: @escaping @MainActor () -> Void
    ) {
        guard selectedSongID != songID || selectedURL != url else {
            return
        }

        selectedSongID = songID
        selectedURL = url
        image = nil
        loadTask?.cancel()

        guard let songID, let url else { return }

        loadTask = Task { [weak self] in
            do {
                guard url.isFileURL else { return }
                let data = try await Task.detached(priority: .utility) {
                    try Data(contentsOf: url, options: .mappedIfSafe)
                }.value
                try Task.checkCancellation()
                guard let sourceImage = CIImage(
                        data: data,
                        options: [.applyOrientationProperty: true]
                      ),
                      let loadedImage = self?.makeDisplayImage(
                        from: sourceImage
                      ),
                      self?.selectedSongID == songID,
                      self?.selectedURL == url else {
                    return
                }

                self?.image = loadedImage
                onImageLoaded()
            } catch {
                return
            }
        }
    }

    private func makeDisplayImage(from sourceImage: CIImage) -> CGImage? {
        let extent = sourceImage.extent.integral
        guard !extent.isEmpty, !extent.isInfinite else { return nil }

        let maximumDimension = max(extent.width, extent.height)
        let preparedImage: CIImage
        if maximumDimension > 480 {
            let scale = 480 / maximumDimension
            preparedImage = sourceImage.transformed(
                by: CGAffineTransform(scaleX: scale, y: scale)
            )
        } else {
            preparedImage = sourceImage
        }

        let outputExtent = preparedImage.extent.integral
        return context.createCGImage(
            preparedImage,
            from: outputExtent,
            format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
        )
    }
}
