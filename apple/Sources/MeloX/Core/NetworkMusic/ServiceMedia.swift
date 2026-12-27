import Foundation

nonisolated enum ServiceMedia {
    static func artwork(_ track: ServiceTrack, at url: URL, service: MusicService,
                        password: String, api: MusicServerAPI?) async throws -> Data {
        guard let key = track.cover else { throw ServiceError.response }
        let manager = FileManager.default
        let data: Data
        if let api {
            data = try await api.artwork(key)
        } else {
            let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? manager.removeItem(at: temp) }
            try await MusicShare(service, password: password).download(key, to: temp)
            guard (try temp.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 16 * 1024 * 1024 else { throw ServiceError.tooLarge }
            data = try Data(contentsOf: temp)
        }
        guard let jpg = ArtworkThumbnailEncoder.jpegData(from: data, maximumPixelSize: 1024) else { throw ServiceError.response }
        try Task.checkCancellation()
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try jpg.write(to: url, options: .atomic)
        return jpg
    }

    static func fetch(_ track: ServiceTrack, service: MusicService, password: String,
                      api: MusicServerAPI?) async throws -> LocalMusicTrack {
        let manager = FileManager.default
        let dest = track.cacheDirectory
        let filename = "audio.\(track.ext)"
        guard LocalMusicLibrary.audioExtensions.contains(track.ext) else { throw ServiceError.response }
        if let data = try? Data(contentsOf: dest.appending(path: "track.json")),
           let cached = try? JSONDecoder().decode(LocalMusicTrack.self, from: data),
           cached.id == track.id, manager.fileExists(atPath: dest.appending(path: filename).path) {
            try? manager.setAttributes([.modificationDate: Date()], ofItemAtPath: dest.path)
            return cached
        }
        let temp = ServiceFiles.cache(track.serviceID).appending(path: ".pending-\(UUID().uuidString)", directoryHint: .isDirectory)
        try manager.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: temp) }
        let file = temp.appending(path: filename)
        if let api {
            try await api.download(track.key, to: file)
        } else {
            let share = try MusicShare(service, password: password)
            try await share.download(track.key, to: file)
            try Task.checkCancellation()
            if let key = track.sidecar {
                let suffix = (key as NSString).pathExtension.lowercased()
                if ["lrc", "yrc", "ttml", "txt"].contains(suffix) {
                    try? await share.download(key, to: temp.appending(path: "audio.\(suffix)"))
                }
            }
        }
        try Task.checkCancellation()
        guard (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0 else { throw ServiceError.incomplete }
        let metadata = try await LocalMusicLibrary.readMetadata(at: file, fallbackTitle: track.title,
            id: track.id, location: nil, artworkDirectory: temp, fileExtension: track.ext)
        try JSONEncoder().encode(metadata).write(to: temp.appending(path: "track.json"), options: .atomic)
        try Task.checkCancellation()
        if manager.fileExists(atPath: dest.path) { try manager.removeItem(at: dest) }
        try manager.moveItem(at: temp, to: dest)
        trimCache(keeping: dest)
        return metadata
    }

    static func source(_ id: Int, doP: Bool) async throws -> PlaybackSource {
        let metadata = try await NetworkMusicStore.shared.prepare(id)
        guard let track = await NetworkMusicStore.shared.track(for: id) else { throw ServiceError.disconnected }
        let directory = track.cacheDirectory
        let audio = directory.appending(path: "audio.\(metadata.fileExtension)")
        let passthrough = doP && LocalAudioDecoder.dsdExtensions.contains(metadata.fileExtension)
        let playback = passthrough ? audio : try await LocalAudioDecoder.decodeIfNeeded(audio, into: directory)
        return PlaybackSource(url: playback, bitrate: metadata.audioInfo?.bitrate, format: metadata.fileExtension,
                              doPURL: passthrough ? audio : nil)
    }

    // This budget applies only to the app's network cache. Never enumerate
    // Documents, user-selected folders or the local import directory here.
    private static func trimCache(keeping current: URL) {
        let manager = FileManager.default
        func contents(_ folder: URL) -> [URL] {
            (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                                              options: [.skipsHiddenFiles])) ?? []
        }
        var used = 0
        var candidates: [(URL, Date, Int)] = []
        for service in contents(ServiceFiles.cacheRoot) where UUID(uuidString: service.lastPathComponent) != nil {
            for folder in contents(service) where folder.lastPathComponent.hasPrefix("-") {
                let size = contents(folder).reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
                used += size
                let modified = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                if folder.path != current.path, modified.timeIntervalSinceNow < -600 { candidates.append((folder, modified, size)) }
            }
        }
        for (url, _, size) in candidates.sorted(by: { $0.1 < $1.1 }) {
            guard used > 1_073_741_824 else { break }
            if (try? manager.removeItem(at: url)) != nil { used -= size }
        }
    }
}
