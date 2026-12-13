import Foundation

struct PlaybackSource: Equatable, Sendable {
    let url: URL
    let headers: [String: String]
    let bitrate: Int?
    let format: String?
    let folderAccess: LocalMusicFolderAccess?

    nonisolated init(
        url: URL,
        bitrate: Int?,
        format: String?,
        headers: [String: String] = [:],
        folderAccess: LocalMusicFolderAccess? = nil
    ) {
        self.folderAccess = folderAccess
        self.headers = headers
        self.url = url
        self.bitrate = bitrate
        self.format = format
    }

    var preferredForwardBufferDuration: TimeInterval {
        guard !url.isFileURL else { return 0 }
        if (bitrate ?? 0) >= 1_000_000 {
            return 16
        }
        return 8
    }
}
