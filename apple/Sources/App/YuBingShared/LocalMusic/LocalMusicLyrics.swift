import AVFoundation
import Foundation

extension LocalMusicLibrary {
    func importLyrics(_ url: URL, for id: Int) async throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let document = try LocalLyricsDocument(contentsOf: url)
        _ = try document.resolve()
        let destination = importedLyricsURL(id, forWriting: true)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(document).write(to: destination, options: .atomic)
    }

    func migrateLyricsIfValid(_ url: URL, for id: Int) async throws {
        guard !FileManager.default.fileExists(atPath: importedLyricsURL(id).path) else { return }
        do {
            try await importLyrics(url, for: id)
        } catch is LocalLyricsError {
            return
        }
    }

    func localLyrics(
        for id: Int,
        metadataTitle: String? = nil
    ) async throws -> LocalResolvedLyrics? {
        if let data = try? Data(contentsOf: importedLyricsURL(id)) {
            let document = try JSONDecoder().decode(LocalLyricsDocument.self, from: data)
            return try document.resolve(metadataTitle: metadataTitle)
        }
        let audio = try await source(for: id, doPEnabled: true)
        defer { withExtendedLifetime(audio) {} }
        try Task.checkCancellation()
        let translation = supplemental(for: audio.url, suffixes: ["translation", "trans", "translated", "tr"])
        let romanization = supplemental(for: audio.url, suffixes: ["romanization", "roma", "romaji"])
        // Keep sidecars as a fallback. FLAC files can carry enhanced word
        // timing and translated lines in their embedded lyrics, so a plain
        // sidecar must not win before the embedded track is examined.
        var fallback: LocalResolvedLyrics?
        for url in sidecars(for: audio.url) {
            try Task.checkCancellation()
            if let lyrics = try? LocalLyricsDocument(contentsOf: url, translation: translation, romanization: romanization)
                .resolve(metadataTitle: metadataTitle) {
                if fallback == nil { fallback = lyrics }
            }
        }
        func embeddedLyrics(_ text: String) -> LocalResolvedLyrics? {
            try? LocalLyricsDocument(embedded: text, translation: translation, romanization: romanization)
                .resolve(metadataTitle: metadataTitle)
        }
        if audio.url.pathExtension.lowercased() == "flac",
           let tags = try? FLACTags.read(from: audio.url) {
            for candidate in tags.lyricCandidates {
                try Task.checkCancellation()
                guard let parsed = embeddedLyrics(candidate) else { continue }
                if !parsed.lines.isEmpty { return parsed }
                if fallback == nil { fallback = parsed }
            }
        }
        let asset = AVURLAsset(url: audio.url)
        if let embedded = try? await asset.load(.lyrics), let parsed = embeddedLyrics(embedded) {
            if !parsed.lines.isEmpty { return parsed }
            if fallback == nil { fallback = parsed }
        }
        try Task.checkCancellation()
        return fallback
    }

    private func importedLyricsURL(_ id: Int, forWriting: Bool = false) -> URL {
        #if os(macOS) && canImport(TagLibSwift)
        let current = root.appending(path: ".lyrics-overrides/\(id).json")
        if forWriting || FileManager.default.fileExists(atPath: current.path) { return current }
        #endif
        return folder(id).appending(path: "lyrics.json")
    }

    private func sidecars(for audio: URL) -> [URL] {
        let directory = audio.deletingLastPathComponent()
        let basename = audio.deletingPathExtension()
        let formats: [LocalLyricsDocument.Format] =
            [.ttml, .yrc, .lrc, .eslrc, .txt, .srt, .ass]
        // On case-insensitive volumes, direct lookups avoid listing a large music folder for every song.
        if (try? directory.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]))?
            .volumeSupportsCaseSensitiveNames == false {
            return formats.map { basename.appendingPathExtension($0.rawValue) }
        }
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )) ?? []
        let matches = files.filter {
            $0.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(basename.lastPathComponent) == .orderedSame
        }
        return formats.compactMap { format in
            matches.first { $0.pathExtension.lowercased() == format.rawValue }
        }
    }
    private func supplemental(for audio: URL, suffixes: [String]) -> String? {
        let stem = audio.deletingPathExtension()
        return suffixes.lazy.compactMap { suffix in
            let url = stem.appendingPathExtension(suffix).appendingPathExtension("lrc")
            return try? LocalLyricsDocument.readText(url)
        }.first
    }
}
