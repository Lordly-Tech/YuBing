import CoreFoundation
import Foundation
import UniformTypeIdentifiers

nonisolated struct LocalLyricsDocument: Codable {
    enum Format: String, Codable, CaseIterable {
        case ttml, yrc, lrc, txt
    }

    let format: Format?
    let text: String
    let translation: String?
    let romanization: String?

    static var contentTypes: [UTType] {
        Format.allCases.compactMap { UTType(filenameExtension: $0.rawValue) } + [.plainText, .xml]
    }

    init(contentsOf url: URL, translation: String? = nil, romanization: String? = nil) throws {
        guard let format = Format(rawValue: url.pathExtension.lowercased()) else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        let text = try Self.readText(url)
        self.format = format
        self.text = text
        self.translation = translation
        self.romanization = romanization
    }

    init(embedded: String, translation: String? = nil, romanization: String? = nil) {
        format = nil
        text = embedded
        self.translation = translation
        self.romanization = romanization
    }

    static func readText(_ url: URL) throws -> String {
        let maximumSize = 4 * 1024 * 1024
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: maximumSize + 1) ?? Data()
        guard data.count <= maximumSize else { throw CocoaError(.fileReadTooLarge) }
        let hasUTF16BOM = data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff])
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        ))
        guard let text = String(data: data, encoding: hasUTF16BOM ? .utf16 : .utf8)
                ?? String(data: data, encoding: gb18030) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return text
    }

    func resolve(metadataTitle: String? = nil) throws -> LocalResolvedLyrics {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}")))
        guard !content.isEmpty, content.utf8.count <= 4 * 1024 * 1024 else { throw LocalLyricsError.unavailable }
        guard !content.localizedCaseInsensitiveContains("<!DOCTYPE"),
              !content.localizedCaseInsensitiveContains("<!ENTITY") else { throw LocalLyricsError.unavailable }
        let isTTML = format == .ttml || content.hasPrefix("<?xml") || content.hasPrefix("<tt")
        if isTTML {
            let lines = TTMLLyricParser.parse(content)
            guard !lines.isEmpty else { throw LocalLyricsError.unavailable }
            return LocalResolvedLyrics(lines: lines, plainText: nil)
        }
        let isYRC = format == .yrc || content.range(of: #"(?m)^\[\d+,\d+\]"#, options: .regularExpression) != nil
        let parsedLines = LyricParser.parse(
            yrc: isYRC ? content : "",
            lrc: isYRC ? "" : LocalLibraryLRC.applyingOffset(to: content),
            translatedLRC: LocalLibraryLRC.applyingOffset(to: translation ?? ""),
            romanizedLRC: LocalLibraryLRC.applyingOffset(to: romanization ?? "")
        )
        let lines = isYRC || content.range(of: #"<\d+:\d+"#, options: .regularExpression) != nil
            ? parsedLines
            : Self.removingLeadingTitleAndMusicCue(
                from: parsedLines,
                matching: metadataTitle
            )
        if !lines.isEmpty {
            return LocalResolvedLyrics(lines: lines.map(LocalLibraryLRC.resolvingEnhancedTiming), plainText: nil)
        }
        let plainText = LocalLibraryLRC.plainText(content)
        guard !plainText.isEmpty else { throw LocalLyricsError.unavailable }
        return LocalResolvedLyrics(lines: [], plainText: plainText)
    }

    private static func removingLeadingTitleAndMusicCue(
        from lines: [LyricLine],
        matching metadataTitle: String?
    ) -> [LyricLine] {
        guard lines.count >= 3,
              let metadataTitle,
              let title = lines.first,
              let cue = lines.dropFirst().first,
              let firstVocal = lines.dropFirst(2).first,
              title.time < cue.time,
              cue.time < firstVocal.time,
              firstVocal.time - cue.time >= 10,
              !normalizedLyricText(metadataTitle).isEmpty,
              normalizedLyricText(title.text)
                == normalizedLyricText(metadataTitle),
              isMusicEditingCue(cue.text) else {
            return lines
        }
        return Array(lines.dropFirst(2))
    }

    private static func normalizedLyricText(_ text: String) -> String {
        String(
            text.folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: .current
            )
            .filter { $0.isLetter || $0.isNumber }
        )
    }

    private static func isMusicEditingCue(_ text: String) -> Bool {
        let cue = normalizedLyricText(text)
        return [
            "music",
            "instrumental",
            "伴奏",
            "纯音乐",
            "間奏",
            "间奏",
        ].contains(cue)
    }
}

struct LocalResolvedLyrics: Sendable {
    let lines: [LyricLine]
    let plainText: String?
}

enum LocalLyricsError: LocalizedError {
    case unavailable
    var errorDescription: String? { L10n.string("ui.error.lyrics.unavailable") }
}
