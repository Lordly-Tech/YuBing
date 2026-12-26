import Foundation
import CryptoKit
@preconcurrency import SFBAudioEngine

extension LocalMusicLibrary {
    func updateMetadata(_ edited: LocalMusicTrack, artwork: Data? = nil) async throws {
        guard !edited.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              [edited.trackNumber, edited.discNumber].compactMap({ $0 }).allSatisfy({ $0 > 0 }) else {
            throw TagWriteError.invalid
        }
        await beginScan()
        defer { endScan() }
        try Task.checkCancellation()
        let current = try metadata(for: edited.id)
        guard current.location == edited.location, current.excludedFromScan != true else {
            throw TagWriteError.changed
        }
        var jpeg: Data?
        if let artwork {
            jpeg = ArtworkThumbnailEncoder.jpegData(from: artwork, maximumPixelSize: 1024,
                                                    compressionQuality: 0.9, maximumByteCount: 8 * 1024 * 1024)
            guard jpeg != nil else { throw CocoaError(.fileReadCorruptFile) }
        } else if let cached = current.customArtworkName, current.hasEditedMetadata == true {
            // Migrate previously library-only edits on an explicit save of this track.
            jpeg = try Data(contentsOf: folder(current.id).appending(path: cached))
        }
        var others: [LocalMusicTrack] = []
        if artwork != nil, edited.album != nil, let albumID = edited.song(in: root).album?.id {
            others = try tracks().filter { $0.id != edited.id && $0.song(in: root).album?.id == albumID }
        }
        let changes = current.tagChanges(to: edited)
        guard !changes.isEmpty || jpeg != nil else { return }
        try writeTags(current, changes: changes, edited: edited, jpeg: jpeg)
        var failures = 0
        for track in others {
            try Task.checkCancellation()
            do { try writeTags(track, changes: [:], edited: nil, jpeg: jpeg) }
            catch is CancellationError { throw CancellationError() }
            catch { failures += 1 }
        }
        if failures > 0 { throw TagWriteError.partial(failures) }
    }

    private func writeTags(_ track: LocalMusicTrack, changes: [String: String],
                           edited: LocalMusicTrack?, jpeg: Data?) throws {
        // Never edit a temporary PCM decode or a DoP stream.
        let directory = folder(track.id)
        let target: URL
        var access: LocalMusicFolderAccess?
        if let location = track.location {
            let base = location.folderID == Self.legacyFolderID ? legacyRoot : try folders.resolve(location.folderID)
            access = LocalMusicFolderAccess(base)
            guard let file = Self.containedURL(relativePath: location.relativePath, in: base) else {
                throw CocoaError(.fileWriteNoPermission)
            }
            target = file
        } else {
            target = directory.appending(path: "audio").appendingPathExtension(track.fileExtension)
        }
        defer { withExtendedLifetime(access) {} }
        var updated = track
        if let edited {
            updated.applyMetadata(from: edited)
            updated.hasEditedMetadata = nil
        }
        if let jpeg {
            let hash = SHA256.hash(data: jpeg).prefix(8).map { String(format: "%02x", $0) }.joined()
            let name = "cover-\(hash).jpg"
            try jpeg.write(to: directory.appending(path: name), options: .atomic)
            updated.artworkName = name
            updated.customArtworkName = nil
        }
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordinationError) { url in
            do {
                let newURL = try Self.replaceTags(at: url, expected: track.location, changes: changes, jpeg: jpeg)
                if let location = track.location {
                    let values = try URL(fileURLWithPath: newURL.path).resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                    updated.location = LocalMusicLocation(folderID: location.folderID, relativePath: location.relativePath,
                                                         modified: values.contentModificationDate, byteCount: values.fileSize)
                }
            } catch { writeError = error }
        }
        if let writeError { throw writeError }
        if let coordinationError { throw coordinationError }
        try save(updated, in: directory)
    }

    private nonisolated static func replaceTags(at url: URL, expected: LocalMusicLocation?,
                                                changes: [String: String], jpeg: Data?) throws -> URL {
        let manager = FileManager.default
        let ext = url.pathExtension.lowercased()
        guard ext == "flac" || AudioFile.supportedPathExtensions.contains(ext) else {
            throw TagWriteError.unsupported(ext)
        }
        guard manager.isWritableFile(atPath: url.path) else { throw CocoaError(.fileWriteNoPermission) }
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let original = try url.resourceValues(forKeys: keys)
        guard original.isRegularFile == true else { throw TagWriteError.changed }
        if let expected, expected.modified != original.contentModificationDate || expected.byteCount != original.fileSize {
            throw TagWriteError.changed
        }
        // Keep the staging file on the same volume so replacement is atomic.
        let staged = url.deletingLastPathComponent().appending(path: ".yubing-\(UUID().uuidString).\(ext)")
        defer { try? manager.removeItem(at: staged) }
        if ext == "flac" {
            try FLACTags.writeCopy(from: url, to: staged, changes: changes, artwork: jpeg)
        } else {
            try manager.copyItem(at: url, to: staged)
            try writeAndVerifyTags(at: staged, changes: changes, jpeg: jpeg)
        }
        try Task.checkCancellation()
        let latest = try URL(fileURLWithPath: url.path).resourceValues(forKeys: keys)
        guard original.contentModificationDate == latest.contentModificationDate, original.fileSize == latest.fileSize else {
            throw TagWriteError.changed
        }
        return try manager.replaceItemAt(url, withItemAt: staged) ?? url
    }

    private nonisolated static func writeAndVerifyTags(at url: URL, changes: [String: String], jpeg: Data?) throws {
        let file = try AudioFile(readingPropertiesAndMetadataFrom: url)
        let tags = file.metadata
        let lyrics = tags.lyrics
        let before = file.properties
        for (key, value) in changes {
            let text = value.isEmpty ? nil : value
            switch key {
            case "TITLE": tags.title = text
            case "ARTIST": tags.artist = text
            case "ALBUM": tags.albumTitle = text
            case "ALBUMARTIST": tags.albumArtist = text
            case "TRACKNUMBER": tags.trackNumber = Int(value)
            case "DISCNUMBER": tags.discNumber = Int(value)
            default: throw TagWriteError.failed
            }
        }
        if let jpeg {
            tags.removeAttachedPicturesOfType(.frontCover)
            if ["m4a", "mp4", "m4b"].contains(url.pathExtension.lowercased()) {
                tags.removeAttachedPicturesOfType(.other)
            }
            tags.attachPicture(AttachedPicture(imageData: jpeg, type: .frontCover))
        }
        try file.writeMetadata()
        let check = try AudioFile(readingPropertiesAndMetadataFrom: url)
        let after = check.properties
        let actual = check.metadata
        guard before.frameLength == after.frameLength, before.sampleRate == after.sampleRate,
              before.channelCount == after.channelCount, before.bitDepth == after.bitDepth,
              lyrics == actual.lyrics else { throw TagWriteError.failed }
        if let jpeg, !actual.attachedPictures.contains(where: { $0.imageData == jpeg }) { throw TagWriteError.failed }
        let fields: [String: String] = [
            "TITLE": actual.title ?? "", "ARTIST": actual.artist ?? "", "ALBUM": actual.albumTitle ?? "",
            "ALBUMARTIST": actual.albumArtist ?? "", "TRACKNUMBER": actual.trackNumber.map(String.init) ?? "",
            "DISCNUMBER": actual.discNumber.map(String.init) ?? ""
        ]
        for (key, value) in changes where fields[key] != value { throw TagWriteError.failed }
    }
}

private extension LocalMusicTrack {
    func tagChanges(to edited: LocalMusicTrack) -> [String: String] {
        var changes: [String: String] = [:]
        func field(_ key: String, _ old: String?, _ new: String?) {
            if old != new || hasEditedMetadata == true { changes[key] = new ?? "" }
        }
        field("TITLE", title, edited.title)
        field("ARTIST", artist, edited.artist)
        field("ALBUM", album, edited.album)
        field("ALBUMARTIST", albumArtist, edited.albumArtist)
        field("TRACKNUMBER", trackNumber.map(String.init), edited.trackNumber.map(String.init))
        field("DISCNUMBER", discNumber.map(String.init), edited.discNumber.map(String.init))
        return changes
    }
}

private enum TagWriteError: LocalizedError {
    case invalid, changed, failed, unsupported(String), partial(Int)

    var errorDescription: String? {
        switch self {
        case .invalid: L10n.string("ui.metadata.invalid")
        case .changed: L10n.string("ui.metadata.changed")
        case .failed: L10n.string("ui.metadata.failed")
        case .unsupported(let ext): L10n.format("ui.metadata.unsupported", ext.uppercased())
        case .partial(let count): L10n.format("ui.metadata.partial", count)
        }
    }
}
