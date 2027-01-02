import AVFoundation
import Foundation
import CryptoKit
import UniformTypeIdentifiers
import YBAudio
@preconcurrency import SFBAudioEngine

nonisolated struct LocalMusicTrack: Codable, Identifiable, Sendable {
    let id: Int
    var title: String
    var artist: String?
    var album: String?
    let durationMS: Int
    let fileExtension: String
    var location: LocalMusicLocation?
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
    static let shared = LocalMusicLibrary(serviceCounts: {
        await NetworkMusicStore.shared.restoredCounts()
    })
    // Reserve a separate identity range for app-managed files in persisted queues.
    nonisolated static let identifiers = Int.min / 2 ..< Int.min / 4
    nonisolated let root: URL
    private var scanInProgress = false
    private var scanWaiters: [CheckedContinuation<Void, Never>] = []
    private var importIndex: [TrackKey: [Int]]?
    private var audioIdentities: [Int: Data] = [:]
    private var duplicateIDs: [Int: Int] = [:]
    private let serviceCounts: @Sendable () async -> [UUID: Int]
    private let proAccess: @Sendable () async -> Bool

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
         legacyRoot: URL = URL.documentsDirectory.appending(path: "YuBing Library"),
         serviceCounts: @escaping @Sendable () async -> [UUID: Int] = { [:] },
         proAccess: @escaping @Sendable () async -> Bool = { await ProStore.shared.hasAccess() }) {
        self.root = root
        self.legacyRoot = legacyRoot
        self.serviceCounts = serviceCounts
        self.proAccess = proAccess
    }

    private func localCount() throws -> Int {
        if importIndex == nil { _ = try librarySnapshot() }
        let count = importIndex?.values.reduce(0) { $0 + $1.count } ?? 0
        return max(0, count - duplicateIDs.count)
    }

    func checkNewSong() async throws {
        if await proAccess() { return }
        let remote = await serviceCounts().values.reduce(0, +)
        guard try localCount() + remote < ImportLimitReached.freeLimit else { throw ImportLimitReached() }
    }

    func serviceLimit(for id: UUID) async throws -> ServiceImportLimit? {
        if await proAccess() { return nil }
        let counts = await serviceCounts()
        return ServiceImportLimit(local: try localCount(), counts: counts, serviceID: id)
    }

    // Don't lock local imports while a NAS is being enumerated. Serialize just
    // the final check and publication with other services and local imports.
    func commitService(id: UUID, count: Int, save: @MainActor @Sendable () async throws -> Void) async throws {
        await beginScan()
        defer { endScan() }
        try Task.checkCancellation()
        let limit = try await serviceLimit(for: id)
        try Task.checkCancellation()
        try limit?.check(count)
        try await save()
    }

    var folders: LocalMusicFolders {
        LocalMusicFolders(directory: root.appending(path: ".folders"))
    }

    func storedTracks(includingExcluded: Bool = false) throws -> [LocalMusicTrack] {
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

    func tracks() throws -> [LocalMusicTrack] {
        try librarySnapshot().tracks
    }

    // Keep scan ownership by path. Only compare audio when the release and
    // track match, so unrelated editions and untagged files stay separate.
    private nonisolated struct TrackKey: Hashable {
        let title, artist, album, albumArtist, format: String
        let disc, number: Int?
        let duration: Int

        init(_ track: LocalMusicTrack) {
            title = track.title.lowercased()
            artist = track.artist?.lowercased() ?? ""
            album = track.album?.lowercased() ?? ""
            albumArtist = (track.albumArtist ?? track.artist)?.lowercased() ?? ""
            format = track.fileExtension.lowercased()
            disc = track.discNumber
            number = track.trackNumber
            duration = track.durationMS
        }
    }

    func librarySnapshot() throws -> (tracks: [LocalMusicTrack], aliases: [Int: Int]) {
        let records = try storedTracks()
        let groups = Dictionary(grouping: records, by: TrackKey.init)
        importIndex = groups.mapValues { $0.map(\.id) }
        var aliases: [Int: Int] = [:]
        for group in groups.values where group.count > 1 {
            var originals: [Data: Int] = [:]
            let ranked = group.map { track in
                let directory = folder(track.id)
                let lyrics = FileManager.default.fileExists(atPath: directory.appending(path: "lyrics.json").path)
                let sidecar = ["ttml", "yrc", "lrc", "txt"].contains {
                    FileManager.default.fileExists(atPath: directory.appending(path: "audio.\($0)").path)
                }
                let rank = (lyrics ? 4 : 0) + (sidecar ? 2 : 0) + (track.location == nil ? 1 : 0)
                return (track: track, rank: rank)
            }.sorted {
                if $0.rank != $1.rank { return $0.rank > $1.rank }
                let lhs = $0.track.addedAt ?? .distantPast
                let rhs = $1.track.addedAt ?? .distantPast
                return lhs == rhs ? $0.track.id < $1.track.id : lhs < rhs
            }
            for (track, _) in ranked {
                guard let identity = try? audioIdentity(for: track) else { continue }
                if let original = originals[identity] { aliases[track.id] = original }
                else { originals[identity] = track.id }
            }
        }
        duplicateIDs = aliases
        return (records.filter { aliases[$0.id] == nil }, aliases)
    }

    private func audioIdentity(for track: LocalMusicTrack) throws -> Data {
        if let cached = audioIdentities[track.id] { return cached }
        let url: URL
        var access: LocalMusicFolderAccess?
        if let location = track.location {
            let base = location.folderID == Self.legacyFolderID ? legacyRoot : try folders.resolve(location.folderID)
            access = LocalMusicFolderAccess(base)
            guard let file = Self.containedURL(relativePath: location.relativePath, in: base) else {
                throw CocoaError(.fileReadNoPermission)
            }
            url = file
        } else {
            url = folder(track.id).appending(path: "audio").appendingPathExtension(track.fileExtension)
        }
        defer { withExtendedLifetime(access) {} }
        let identity = try Self.audioIdentity(at: url)
        audioIdentities[track.id] = identity
        return identity
    }

    private nonisolated static func audioIdentity(at url: URL) throws -> Data {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        if url.pathExtension.lowercased() == "flac" {
            if let identity = try FLACTags.audioIdentity(from: file) { return identity }
            try file.seek(toOffset: 0)
        }
        var digest = SHA256()
        while let chunk = try file.read(upToCount: 512 * 1024), !chunk.isEmpty {
            digest.update(data: chunk)
        }
        guard try file.offset() > 0 else { throw CocoaError(.fileReadCorruptFile) }
        return Data(digest.finalize())
    }

    @discardableResult
    func importFile(_ url: URL) async throws -> Int {
        await beginScan()
        defer { endScan() }
        try Task.checkCancellation()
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
        if importIndex == nil { _ = try librarySnapshot() }
        let key = TrackKey(track)
        let candidates = importIndex?[key] ?? []
        if !candidates.isEmpty, let identity = try? Self.audioIdentity(at: audio) {
            for id in candidates {
                guard let existing = try? metadata(for: id),
                      (try? audioIdentity(for: existing)) == identity else { continue }
                Self.copyLyricSidecars(for: audio, into: folder(id), using: manager)
                return id
            }
        }
        try await checkNewSong()
        try Task.checkCancellation()
        try writeRecord(track, in: staging)
        try manager.moveItem(at: staging, to: folder(track.id))
        importIndex?[key, default: []].append(track.id)
        return track.id
    }

    nonisolated static func readMetadata(at url: URL, fallbackTitle: String, id: Int,
                                        location: LocalMusicLocation?, artworkDirectory: URL,
                                        fileExtension: String? = nil) async throws -> LocalMusicTrack {
        func nonempty(_ text: String?) -> String? {
            guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            return text
        }
        func cacheArtwork(_ data: Data?) throws -> String? {
            guard let data, let image = ArtworkThumbnailEncoder.jpegData(from: data, maximumPixelSize: 1024) else { return nil }
            let hash = SHA256.hash(data: image).prefix(8).map { String(format: "%02x", $0) }.joined()
            let name = "cover-\(hash).jpg"
            try FileManager.default.createDirectory(at: artworkDirectory, withIntermediateDirectories: true)
            try image.write(to: artworkDirectory.appending(path: name), options: .atomic)
            return name
        }
        let extensionName = url.pathExtension.lowercased()
        // Ogg keeps Vorbis comments and embedded pictures on the audio stream.
        let ogg = LocalAudioDecoder.oggExtensions.contains(extensionName)
            ? try? AudioFile(readingPropertiesAndMetadataFrom: url).metadata : nil
        let asset = AVURLAsset(url: url)
        if (try? await asset.loadTracks(withMediaType: .audio).isEmpty) != false {
            guard let decoded = LocalAudioDecoder.metadata(url) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return LocalMusicTrack(
                id: id, title: nonempty(ogg?.title) ?? decoded.title ?? fallbackTitle,
                artist: nonempty(ogg?.artist) ?? decoded.artist,
                album: nonempty(ogg?.albumTitle) ?? decoded.album, durationMS: decoded.duration.isFinite
                    ? Int(min(max(decoded.duration, 0), 365 * 86_400) * 1_000) : 0,
                fileExtension: fileExtension ?? url.pathExtension.lowercased(), location: location,
                albumArtist: nonempty(ogg?.albumArtist), trackNumber: ogg?.trackNumber, discNumber: ogg?.discNumber,
                artworkName: try cacheArtwork(ogg?.attachedPictures.first?.imageData),
                addedAt: Date(), audioInfo: LocalAudioDecoder.audioInfo(url)
            )
        }
        let metadata = (try? await asset.load(.commonMetadata)) ?? []
        let extraMetadata = (try? await asset.load(.metadata)) ?? []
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
        let cachedArtworkName = try cacheArtwork(flac?.artwork ?? ogg?.attachedPictures.first?.imageData ?? assetArtwork)
        return LocalMusicTrack(
            id: id, title: nonempty(flac?["TITLE"]) ?? nonempty(ogg?.title) ?? nonempty(title) ?? fallbackTitle,
            artist: nonempty(flac?["ARTIST"]) ?? nonempty(ogg?.artist) ?? nonempty(artist),
            album: nonempty(flac?["ALBUM"]) ?? nonempty(ogg?.albumTitle) ?? nonempty(album),
            durationMS: duration.isFinite ? Int(min(max(duration, 0), 365 * 86_400) * 1_000) : 0,
            fileExtension: fileExtension ?? extensionName, location: location,
            albumArtist: nonempty(flac?["ALBUMARTIST"]) ?? nonempty(flac?["ALBUM ARTIST"]) ?? nonempty(ogg?.albumArtist) ?? nonempty(albumArtist),
            trackNumber: ogg?.trackNumber ?? ordinal(flac?["TRACKNUMBER"] ?? trackNumber),
            discNumber: ogg?.discNumber ?? ordinal(flac?["DISCNUMBER"] ?? discNumber),
            artworkName: cachedArtworkName, addedAt: Date(),
            audioInfo: LocalAudioDecoder.audioInfo(url)
        )
    }

    private func writeRecord(_ track: LocalMusicTrack, in directory: URL) throws {
        try JSONEncoder().encode(track).write(to: directory.appending(path: "track.json"), options: .atomic)
    }

    func save(_ track: LocalMusicTrack, in directory: URL) throws {
        try writeRecord(track, in: directory)
        importIndex = nil
        audioIdentities[track.id] = nil
    }

    func metadata(for id: Int) throws -> LocalMusicTrack {
        try readTrack(in: folder(id))
    }

    func removeFromLibrary(_ id: Int) async throws {
        await beginScan()
        defer { endScan() }
        try Task.checkCancellation()
        let directory = folder(id)
        var record = try readTrack(in: directory)
        // Do not let an older copy reappear after removing the visible song.
        // Leave the duplicate files on disk and preserve external folder grants.
        for (copy, original) in duplicateIDs where original == id {
            guard var other = try? metadata(for: copy) else { continue }
            other.excludedFromScan = true
            try save(other, in: folder(copy))
        }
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
        importIndex = nil
        audioIdentities[id] = nil
    }

    func source(for id: Int, doPEnabled: Bool = false) async throws -> PlaybackSource {
        if ServiceTrack.isRemote(id) { return try await ServiceMedia.source(id, doP: doPEnabled) }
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

    func audioInfo(for id: Int) async throws -> LocalAudioInfo? {
        if ServiceTrack.isRemote(id) { return await NetworkMusicStore.shared.track(for: id)?.info }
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
            guard !manager.fileExists(atPath: destination.path) else { continue }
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
