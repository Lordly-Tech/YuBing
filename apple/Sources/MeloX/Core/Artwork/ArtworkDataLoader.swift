import Foundation

// Artwork is extracted during import. Never fetch remote artwork in the local player.
enum ArtworkDataLoader {
    nonisolated static func data(from url: URL, preferredPixelSize: Int) async throws -> Data {
        guard url.isFileURL else { throw URLError(.unsupportedURL) }
        return try await Task.detached(priority: .utility) {
            try Data(contentsOf: url, options: .mappedIfSafe)
        }.value
    }
}
