import Foundation

// Only catalogued artwork can trigger a network request.
enum ArtworkDataLoader {
    nonisolated static func data(from url: URL, preferredPixelSize: Int) async throws -> Data {
        guard url.isFileURL else { throw URLError(.unsupportedURL) }
        if url.deletingLastPathComponent().lastPathComponent == "Art",
           url.path.hasPrefix(ServiceFiles.cacheRoot.path + "/"), !FileManager.default.fileExists(atPath: url.path) {
            return try await NetworkMusicStore.shared.artwork(at: url)
        }
        return try await Task.detached(priority: .utility) {
            try Data(contentsOf: url, options: .mappedIfSafe)
        }.value
    }
}
