import AVFoundation
import Foundation
import CryptoKit
import UniformTypeIdentifiers
import YBAudio

nonisolated struct LocalMusicTrack: Codable, Identifiable, Sendable {
    let id: Int
    var title: String
    var artist: String?
    var album: String?
    let durationMS: Int
    let fileExtension: String
    let location: LocalMusicLocation?
    var albumArtist: String?
    var trackNumber: Int?
    var discNumber: Int?
    var artworkName: String?
    var customArtworkName: String?
    var addedAt: Date?
    var excludedFromScan: Bool?
    var audioInfo: LocalAudioInfo? = nil

    var hasEditedMetadata: Bool? = nil

    mutating func applyMetadata(from edited: LocalMusicTrack) {
        title = edited.title
        artist = edited.artist
        album = edited.album
        albumArtist = edited.albumArtist
        trackNumber = edited.trackNumber
        discNumber = edited.discNumber
        customArtworkName = edited.customArtworkName
        if let customArtworkName { artworkName = customArtworkName }
        hasEditedMetadata = true
    }

    func song(in root: URL) -> Song {
        let artworkURL = artworkName.map { root.appending(path: String(id)).appending(path: $0).absoluteString }
        let artists = artist.map { [Artist(id: Self.groupID("artist", $0), name: $0, picURL: artworkURL)] } ?? []
        let albumArtists = albumArtist.map { [Artist(id: Self.groupID("artist", $0), name: $0)] } ?? artists
        // Even a single with no album tag can have cover art.
        let release = (album != nil || artworkURL != nil) ? Album(
            id: album.map { Self.groupID("album", "\($0)\u{1f}\(albumArtist ?? artist ?? "")") } ?? id,
            name: album ?? "", picURL: artworkURL, artists: albumArtists
        ) : nil
        return Song(id: id, name: title, artists: artists, album: release, durationMS: durationMS,
                    trackNumber: trackNumber, disc: discNumber.map(String.init))
    }

    private static func groupID(_ namespace: String, _ value: String) -> Int {
        let normalized = value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let digest = SHA256.hash(data: Data((namespace + "\u{1f}" + normalized).utf8))
        let number = digest.prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        return Int(number & UInt64(Int.max))
    }
}

actor LocalMusicLibrary {
    static let shared = LocalMusicLibrary()
    // Reserve a separate identity range for app-managed files in persisted queues.
    nonisolated static let identifiers = Int.min / 2 ..< Int.min / 4
    nonisolated let root: URL
    private var scanInProgress = false
    private var scanWaiters: [CheckedContinuation<Void, Never>] = []

    // An actor can admit another scan while awaiting AVFoundation metadata.
    // Queue folder changes so a delayed read cannot undo an explicit removal.
    func beginScan() async {
        if scanInProgress {
            await withCheckedContinuation { scanWaiters.append($0) }
        } else {
            scanInProgress = true
        }
    }

    func endScan() {
        if scanWaiters.isEmpty { scanInProgress = false }
        else { scanWaiters.removeFirst().resume() }
    }

    static let legacyFolderID = UUID(uuidString: "9af27081-773a-4a17-9210-4b9e823ea031")!
    nonisolated static let audioExtensions: Set<String> = LocalAudioDecoder.directExtensions.union(LocalAudioDecoder.additionalExtensions)
    nonisolated let legacyRoot: URL

    init(root: URL = URL.applicationSupportDirectory.appending(path: "LocalMusic"),
         legacyRoot: URL = URL.documentsDirectory.appending(path: "YuBing Library")) {
        self.root = root
        self.legacyRoot = legacyRoot
    }

    var folders: LocalMusicFolders {
        LocalMusicFolders(directory: root.appending(path: ".folders"))
    }

    func tracks(includingExcluded: Bool = false) throws -> [LocalMusicTrack] {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let folders = try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )
        return folders.compactMap { url -> LocalMusicTrack? in
            guard let id = Int(url.lastPathComponent), let track = try? readTrack(in: url), track.id == id,
                  includingExcluded || track.excludedFromScan != true else { return nil }
            return track
        }.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    @discardableResult
    func importFile(_ url: URL) async throws -> Int {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let manager = FileManager.default
        let staging = root.appending(path: ".import-" + UUID().uuidString)
        try manager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: staging) }
        let ext = url.pathExtension.lowercased()
        guard Self.audioExtensions.contains(ext) || UTType(filenameExtension: ext)?.conforms(to: .audio) == true else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard (values.fileSize ?? 0) > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let audio = staging.appending(path: "audio").appendingPathExtension(ext)
        var coordinatedError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinatedError) { readable in
            do { try manager.copyItem(at: readable, to: audio) }
            catch { copyError = error }
        }
        if let copyError { throw copyError }
        if let coordinatedError { throw coordinatedError }
        Self.copyLyricSidecars(for: url, into: staging, using: manager)
        let track = try await Self.readMetadata(
            at: audio, fallbackTitle: url.deletingPathExtension().lastPathComponent,
            id: availableID(), location: nil, artworkDirectory: staging,
            fileExtension: ext
        )
        try save(track, in: staging)
        try manager.moveItem(at: staging, to: folder(track.id))
        return track.id
    }

    nonisolated static func readMetadata(at url: URL, fallbackTitle: String, id: Int,
                                        location: LocalMusicLocation?, artworkDirectory: URL,
                                        fileExtension: String? = nil) async throws -> LocalMusicTrack {
        let asset = AVURLAsset(url: url)
        if (try? await asset.loadTracks(withMediaType: .audio).isEmpty) != false {
            guard let decoded = LocalAudioDecoder.metadata(url) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return LocalMusicTrack(
                id: id, title: decoded.title ?? fallbackTitle, artist: decoded.artist,
                album: decoded.album, durationMS: decoded.duration.isFinite
                    ? Int(min(max(decoded.duration, 0), 365 * 86_400) * 1_000) : 0,
                fileExtension: fileExtension ?? url.pathExtension.lowercased(), location: location,
                addedAt: Date(), audioInfo: LocalAudioDecoder.audioInfo(url)
            )
        }
        let metadata = (try? await asset.load(.commonMetadata)) ?? []
        let extraMetadata = (try? await asset.load(.metadata)) ?? []
        let extensionName = url.pathExtension.lowercased()
        let flac = extensionName == "flac" ? try? FLACTags.read(from: url, includeArtwork: true) : nil
        func value(for key: AVMetadataKey) async -> String? {
            let item = AVMetadataItem.metadataItems(from: metadata, withKey: key, keySpace: .common).first
            return try? await item?.load(.stringValue)
        }
        func rawValue(_ identifiers: [String]) async -> String? {
            for id in identifiers {
                if let item = extraMetadata.first(where: { $0.identifier?.rawValue == id }),
                   let value = try? await item.load(.stringValue), !value.isEmpty { return value }
            }
            return nil
        }
        func ordinal(_ text: String?) -> Int? {
            guard let part = text?.split(separator: "/").first, let number = Int(part.trimmingCharacters(in: .whitespaces)), number > 0 else { return nil }
            return number
        }
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        let title = await value(for: .commonKeyTitle)
        let artist = await value(for: .commonKeyArtist)
        let album = await value(for: .commonKeyAlbumName)
        let albumArtist = await rawValue(["itsk/aART", "id3/TPE2"])
        let trackNumber = await rawValue(["itsk/trkn", "id3/TRCK"])
        let discNumber = await rawValue(["itsk/disk", "id3/TPOS"])
        let cover = AVMetadataItem.metadataItems(from: metadata, withKey: AVMetadataKey.commonKeyArtwork, keySpace: .common).first
        let assetArtwork = try? await cover?.load(.dataValue)
        var cachedArtworkName: String?
        if let artwork = flac?.artwork ?? assetArtwork,
           let image = ArtworkThumbnailEncoder.jpegData(from: artwork, maximumPixelSize: 1024) {
            let hash = SHA256.hash(data: image).prefix(8).map { String(format: "%02x", $0) }.joined()
            let name = "cover-\(hash).jpg"
            try FileManager.default.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
            try image.write(to: artworkDirectory.appending(path: name), options: .atomic)
            cachedArtworkName = name
        }
        func nonempty(_ text: String?) -> String? {
            guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return text
        }
        return LocalMusicTrack(
            id: id, title: nonempty(flac?["TITLE"]) ?? nonempty(title) ?? fallbackTitle,
            artist: nonempty(flac?["ARTIST"]) ?? nonempty(artist), album: nonempty(flac?["ALBUM"]) ?? nonempty(album),
            durationMS: duration.isFinite ? Int(min(max(duration, 0), 365 * 86_400) * 1_000) : 0,
            fileExtension: fileExtension ?? extensionName, location: location,
            albumArtist: nonempty(flac?["ALBUMARTIST"]) ?? nonempty(flac?["ALBUM ARTIST"]) ?? nonempty(albumArtist),
            trackNumber: ordinal(flac?["TRACKNUMBER"] ?? trackNumber), discNumber: ordinal(flac?["DISCNUMBER"] ?? discNumber),
            artworkName: cachedArtworkName, addedAt: Date(),
            audioInfo: LocalAudioDecoder.audioInfo(url)
        )
    }

    func save(_ track: LocalMusicTrack, in directory: URL) throws {
        try JSONEncoder().encode(track).write(to: directory.appending(path: "track.json"), options: .atomic)
    }

    func metadata(for id: Int) throws -> LocalMusicTrack {
        try readTrack(in: folder(id))
    }

    func updateMetadata(_ edited: LocalMusicTrack) async throws {
        await beginScan()
        defer { endScan() }
        try Task.checkCancellation()
        var record = try metadata(for: edited.id)
        guard !edited.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (edited.trackNumber ?? 1) > 0, (edited.discNumber ?? 1) > 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
        record.applyMetadata(from: edited)
        try save(record, in: folder(edited.id))
    }

    /// Stores the selected cover beside the imported audio and applies it to
    /// every library track in the same album. Audio files stay untouched.
    func updateArtwork(_ imageData: Data, for id: Int) async throws {
        guard let artwork = ArtworkThumbnailEncoder.jpegData(
            from: imageData,
            maximumPixelSize: 1024,
            compressionQuality: 0.9,
            maximumByteCount: 8 * 1_024 * 1_024
        ) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        await beginScan()
        defer { endScan() }
        try Task.checkCancellation()
        let selected = try metadata(for: id)
        let album = selected.album?.trimmingCharacters(in: .whitespacesAndNewlines)
        let albumArtist = (selected.albumArtist ?? selected.artist)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let records = try tracks(includingExcluded: true)
        let targets = records.filter { candidate in
            guard let album, !album.isEmpty else { return candidate.id == id }
            return candidate.album?.localizedCaseInsensitiveCompare(album) == .orderedSame
                && (candidate.albumArtist ?? candidate.artist)?
                    .localizedCaseInsensitiveCompare(albumArtist ?? "") == .orderedSame
        }
        let digest = SHA256.hash(data: artwork).prefix(8)
            .map { String(format: "%02x", $0) }.joined()
        let name = "custom-cover-\(digest).jpg"
        for var record in targets {
            try Task.checkCancellation()
            let directory = folder(record.id)
            try artwork.write(to: directory.appending(path: name), options: .atomic)
            record.artworkName = name
            record.customArtworkName = name
            record.hasEditedMetadata = true
            try save(record, in: directory)
        }
    }

    func removeFromLibrary(_ id: Int) async throws {
        await beginScan()
        defer { endScan() }
        try Task.checkCancellation()
        let directory = folder(id)
        var record = try readTrack(in: directory)
        if record.location != nil {
            // Automatic scans must respect removal. Explicitly scanning the folder restores it.
            record.excludedFromScan = true
            try save(record, in: directory)
        } else {
            try remove(id)
        }
    }

    func remove(_ id: Int) throws {
        try FileManager.default.removeItem(at: folder(id))
    }

    func source(for id: Int, doPEnabled: Bool = false) async throws -> PlaybackSource {
        let directory = folder(id)
        let track = try readTrack(in: directory)
        let ext = track.fileExtension
        if let location = track.location {
            let base = location.folderID == Self.legacyFolderID ? legacyRoot : try folders.resolve(location.folderID)
            let access = LocalMusicFolderAccess(base)
            guard let url = Self.containedURL(relativePath: location.relativePath, in: access.url) else {
                throw CocoaError(.fileReadNoPermission)
            }
            let isDSD = LocalAudioDecoder.dsdExtensions.contains(ext)
            let playbackURL = isDSD && doPEnabled
                ? url
                : try await LocalAudioDecoder.decodeIfNeeded(url, into: folder(id))
            return PlaybackSource(url: playbackURL,
                                  bitrate: nil, format: ext, folderAccess: access,
                                  doPURL: isDSD && doPEnabled ? url : nil)
        }
        let url = directory.appending(path: "audio").appendingPathExtension(ext)
        let isDSD = LocalAudioDecoder.dsdExtensions.contains(ext)
        let playbackURL = isDSD && doPEnabled
            ? url
            : try await LocalAudioDecoder.decodeIfNeeded(url, into: directory)
        return PlaybackSource(
            url: playbackURL,
            bitrate: nil,
            format: ext,
            doPURL: isDSD && doPEnabled ? url : nil
        )
    }

    func audioInfo(for id: Int) throws -> LocalAudioInfo? {
        let directory = folder(id)
        var track = try readTrack(in: directory)
        if let audioInfo = track.audioInfo, audioInfo.isLossless != nil { return audioInfo }
        let audioURL: URL
        var folderAccess: LocalMusicFolderAccess?
        if let location = track.location {
            let base = location.folderID == Self.legacyFolderID ? legacyRoot : try folders.resolve(location.folderID)
            folderAccess = LocalMusicFolderAccess(base)
            guard let url = Self.containedURL(relativePath: location.relativePath, in: base) else {
                throw CocoaError(.fileReadNoPermission)
            }
            audioURL = url
        } else {
            audioURL = directory.appending(path: "audio").appendingPathExtension(track.fileExtension)
        }
        let result = LocalAudioDecoder.audioInfo(audioURL)
        if let result {
            track.audioInfo = result
            try save(track, in: directory)
        }
        withExtendedLifetime(folderAccess) {}
        return result
    }

    private func readTrack(in directory: URL) throws -> LocalMusicTrack {
        try JSONDecoder().decode(LocalMusicTrack.self, from: Data(contentsOf: directory.appending(path: "track.json")))
    }

    func availableID() -> Int {
        var id = Int.random(in: Self.identifiers)
        while FileManager.default.fileExists(atPath: folder(id).path) { id = Int.random(in: Self.identifiers) }
        return id
    }

    nonisolated static func containedURL(relativePath: String, in directory: URL) -> URL? {
        let base = directory.resolvingSymlinksInPath().standardizedFileURL
        let url = base.appending(path: relativePath).resolvingSymlinksInPath().standardizedFileURL
        guard url.pathComponents.count > base.pathComponents.count,
              url.pathComponents.starts(with: base.pathComponents) else { return nil }
        return url
    }

    func folder(_ id: Int) -> URL {
        root.appending(path: String(id))
    }

    private nonisolated static func copyLyricSidecars(
        for audio: URL,
        into directory: URL,
        using manager: FileManager
    ) {
        let stem = audio.deletingPathExtension().lastPathComponent
        let suffixes = [
            "ttml", "yrc", "lrc", "txt",
            "translation.lrc", "trans.lrc", "translated.lrc", "tr.lrc",
            "romanization.lrc", "roma.lrc", "romaji.lrc",
        ]
        let expectedNames = Set(suffixes.map { "\(stem).\($0)".lowercased() })
        guard let siblings = try? manager.contentsOfDirectory(
            at: audio.deletingLastPathComponent(),
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        var copiedSuffixes = Set<String>()
        for sidecar in siblings.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
            where expectedNames.contains(sidecar.lastPathComponent.lowercased()) {
            guard (try? sidecar.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                continue
            }
            let normalizedName = sidecar.lastPathComponent.lowercased()
            let normalizedStem = stem.lowercased()
            let suffix = String(normalizedName.dropFirst(normalizedStem.count + 1))
            guard copiedSuffixes.insert(suffix).inserted else { continue }
            let destination = directory
                .appending(path: "audio")
                .appendingPathExtension(suffix)
            var coordinationError: NSError?
            var copyError: Error?
            NSFileCoordinator().coordinate(
                readingItemAt: sidecar,
                options: .withoutChanges,
                error: &coordinationError
            ) { readable in
                do { try manager.copyItem(at: readable, to: destination) }
                catch { copyError = error }
            }
            if copyError != nil || coordinationError != nil {
                try? manager.removeItem(at: destination)
                copiedSuffixes.remove(suffix)
            }
        }
    }
}
