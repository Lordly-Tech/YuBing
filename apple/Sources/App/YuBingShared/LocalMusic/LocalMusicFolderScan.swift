import Foundation
import UniformTypeIdentifiers

extension LocalMusicLibrary {
    func rescanFolders() async throws {
        try FileManager.default.createDirectory(at: legacyRoot, withIntermediateDirectories: true)
        let saved = try folders.urls()
        var failure: Error?
        for folder in [legacyRoot] + Array(saved.values) {
            try Task.checkCancellation()
            do { try await scan(folder, automatically: true) }
            catch { if failure == nil { failure = error } }
        }
        if let failure { throw failure }
    }

    // Only explicitly choosing a folder again restores songs removed by the user.
    func scan(_ selectedFolder: URL, automatically: Bool = false,
              progress: (@Sendable (Int) async -> Void)? = nil) async throws {
        await beginScan()
        defer { endScan() }
        try await scanContents(selectedFolder, automatically: automatically, progress: progress, retry: true)
    }

    private func scanContents(_ selectedFolder: URL, automatically: Bool,
                              progress: (@Sendable (Int) async -> Void)?, retry: Bool) async throws {
        try Task.checkCancellation()

        let access = LocalMusicFolderAccess(selectedFolder)
        defer { withExtendedLifetime(access) {} }
        let base = selectedFolder.resolvingSymlinksInPath().standardizedFileURL
        var roots = try folders.urls()
        let legacyBase = legacyRoot.resolvingSymlinksInPath().standardizedFileURL
        roots[Self.legacyFolderID] = legacyBase
        let inLegacy = base.pathComponents.starts(with: legacyBase.pathComponents)
        let folderID = inLegacy ? Self.legacyFolderID : (roots.first {
            $0.value.resolvingSymlinksInPath().standardizedFileURL.path == base.path
        }?.key ?? UUID())
        if !inLegacy {
            if !automatically { try folders.save(selectedFolder, id: folderID) }
            roots[folderID] = base
        }

        var indexed: [String: LocalMusicTrack] = [:]
        for track in try storedTracks(includingExcluded: true) {
            if let location = track.location, let root = roots[location.folderID] {
                indexed[root.resolvingSymlinksInPath().appending(path: location.relativePath).standardizedFileURL.path] = track
            }
        }

        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentTypeKey, .contentModificationDateKey, .fileSizeKey]
        var firstError: Error?
        guard let files = FileManager.default.enumerator(
            at: base, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, error in
                if firstError == nil { firstError = error }
                return true
            }
        ) else { throw CocoaError(.fileReadNoPermission) }

        var scanned = 0
        var reachedLimit = false
        while let url = files.nextObject() as? URL {
            try Task.checkCancellation()
            do {
                let values = try url.resourceValues(forKeys: keys)
                guard values.isRegularFile == true,
                      (values.contentType?.conforms(to: .audio) == true || Self.audioExtensions.contains(url.pathExtension.lowercased())) else { continue }
                let file = url.resolvingSymlinksInPath().standardizedFileURL
                guard file.pathComponents.starts(with: base.pathComponents) else { continue }
                scanned += 1
                if let progress { await progress(scanned) }
                let existing = indexed.removeValue(forKey: file.path)
                if existing == nil || (!automatically && existing?.excludedFromScan == true) {
                    if reachedLimit { continue }
                    do { try await checkNewSong() }
                    catch is ImportLimitReached {
                        reachedLimit = true
                        continue
                    }
                }
                let inDocuments = file.pathComponents.starts(with: legacyBase.pathComponents)
                // Overlapping grants can enumerate the same file. Keep the first
                // resolved owner so the relative path is stable across rescans.
                let owner = inDocuments ? Self.legacyFolderID : (existing?.location?.folderID ?? folderID)
                let ownerRoot = roots[owner]?.resolvingSymlinksInPath().standardizedFileURL ?? base
                let relativePath = file.pathComponents.dropFirst(ownerRoot.pathComponents.count).joined(separator: "/")
                let location = LocalMusicLocation(folderID: owner, relativePath: relativePath,
                                                  modified: values.contentModificationDate, byteCount: values.fileSize)
                if var record = existing, record.location == location {
                    if !automatically, record.excludedFromScan == true {
                        record.excludedFromScan = nil
                        try save(record, in: folder(record.id))
                    }
                    continue
                }
                let id = existing?.id ?? availableID()
                let directory = folder(id)
                var track = try await Self.readMetadata(
                    at: url, fallbackTitle: url.deletingPathExtension().lastPathComponent,
                    id: id, location: location, artworkDirectory: directory,
                    fileExtension: url.pathExtension.lowercased()
                )
                if let existing {
                    track.addedAt = existing.addedAt
                    if existing.hasEditedMetadata == true { track.applyMetadata(from: existing) }
                    if automatically { track.excludedFromScan = existing.excludedFromScan }
                }
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                do { try save(track, in: directory) }
                catch {
                    if existing == nil { try? FileManager.default.removeItem(at: directory) }
                    throw error
                }
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        // A partially unreadable directory must not make its tracks disappear.
        if let firstError { throw firstError }
        var removed = false
        for (path, track) in indexed where track.location?.folderID == folderID {
            // Selecting a subfolder must leave siblings elsewhere in Documents intact.
            guard URL(fileURLWithPath: path).pathComponents.starts(with: base.pathComponents) else { continue }
            try remove(track.id)
            removed = true
        }
        if reachedLimit {
            if removed && retry {
                try await scanContents(selectedFolder, automatically: automatically, progress: nil, retry: false)
            } else {
                throw ImportLimitReached()
            }
        }
    }
}
