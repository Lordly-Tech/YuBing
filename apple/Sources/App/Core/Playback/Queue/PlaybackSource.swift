import Foundation

struct PlaybackSource: Equatable, Sendable {
    let url: URL
    let headers: [String: String]
    let bitrate: Int?
    let format: String?
    let folderAccess: LocalMusicFolderAccess?
    let doPURL: URL?

    nonisolated init(
        url: URL,
        bitrate: Int?,
        format: String?,
        headers: [String: String] = [:],
        folderAccess: LocalMusicFolderAccess? = nil,
        doPURL: URL? = nil
    ) {
        self.folderAccess = folderAccess
        self.headers = headers
        self.url = url
        self.bitrate = bitrate
        self.format = format
        self.doPURL = doPURL
    }

    func withDoPEnabled(_ enabled: Bool) -> PlaybackSource {
        PlaybackSource(
            url: url,
            bitrate: bitrate,
            format: format,
            headers: headers,
            folderAccess: folderAccess,
            doPURL: enabled ? doPURL : nil
        )
    }

    var preferredForwardBufferDuration: TimeInterval {
        guard !url.isFileURL else { return 0 }
        if (bitrate ?? 0) >= 1_000_000 {
            return 16
        }
        return 8
    }
}
