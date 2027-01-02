import CoreFoundation
import Foundation
import UniformTypeIdentifiers

nonisolated struct LocalLyricsDocument: Codable {
    enum Format: String, Codable, CaseIterable {
        case ttml, yrc, lrc, eslrc, txt
        case srt, ass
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
        if format == .srt || format == .ass {
            let lines = LocalSubtitleParser.parse(content, format: format!)
            guard !lines.isEmpty else { throw LocalLyricsError.unavailable }
            return LocalResolvedLyrics(lines: lines, plainText: nil)
        }
        if format == nil || format == .lrc || format == .eslrc {
            if let enhanced = LocalLibraryLRC.enhancedYRC(from: content) {
                let separateTranslation = translation?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let translatedSource = [enhanced.translatedLRC, separateTranslation]
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n")
                let parsedLines = LyricParser.parse(
                    yrc: enhanced.yrc,
                    lrc: "",
                    translatedLRC: translatedSource,
                    romanizedLRC: LocalLibraryLRC.applyingOffset(
                        to: romanization ?? ""
                    )
                )
                if !parsedLines.isEmpty {
                    return LocalResolvedLyrics(
                        lines: parsedLines,
                        plainText: nil
                    )
                }
            }
        }
        let inlineLyrics =
            (format == nil || format == .lrc || format == .eslrc)
            ? Self.separatingInlineTranslation(content)
            : nil
        let source = inlineLyrics?.original ?? content
        let separateTranslation = translation?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let translationSource = separateTranslation.flatMap {
            $0.isEmpty ? nil : $0
        } ?? (inlineLyrics?.translation ?? "")
        let isYRC = format == .yrc || source.range(of: #"(?m)^\[\d+,\d+\]"#, options: .regularExpression) != nil
        let parsedLines = LyricParser.parse(
            yrc: isYRC ? source : "",
            lrc: isYRC ? "" : LocalLibraryLRC.applyingOffset(to: source),
            translatedLRC: LocalLibraryLRC.applyingOffset(to: translationSource),
            romanizedLRC: LocalLibraryLRC.applyingOffset(to: romanization ?? "")
        )
        let lines = isYRC || content.range(of: #"<\d+:\d+"#, options: .regularExpression) != nil
            ? parsedLines
            : Self.removingLeadingTitleAndMusicCue(
                from: parsedLines,
                matching: metadataTitle
            )
        if !lines.isEmpty {
            let enhanced = lines.map(LocalLibraryLRC.resolvingEnhancedTiming)
            return LocalResolvedLyrics(
                lines: enhanced,
                plainText: nil
            )
        }
        let plainText = LocalLibraryLRC.plainText(source)
        guard !plainText.isEmpty else { throw LocalLyricsError.unavailable }
        return LocalResolvedLyrics(lines: [], plainText: plainText)
    }

    private static func separatingInlineTranslation(
        _ source: String
    ) -> (original: String, translation: String)? {
        struct TimedLine {
            let lineIndex: Int
            let time: TimeInterval
            let timestamp: String
            let text: String
        }
        guard let expression = try? NSRegularExpression(
            pattern: #"^\s*(\[(\d{1,3})[:.](\d{1,2}(?:[:.]\d{1,3})?)\])\s*(.*)$"#
        ) else { return nil }
        let lines = source.components(separatedBy: .newlines)
        let timed = lines.enumerated().compactMap { lineIndex, line -> TimedLine? in
            let range = NSRange(line.startIndex..., in: line)
            guard let match = expression.firstMatch(in: line, range: range),
                  let timestampRange = Range(match.range(at: 1), in: line),
                  let minuteRange = Range(match.range(at: 2), in: line),
                  let secondRange = Range(match.range(at: 3), in: line),
                  let textRange = Range(match.range(at: 4), in: line),
                  let minutes = Double(String(line[minuteRange])),
                  let seconds = Double(
                    String(line[secondRange])
                        .replacingOccurrences(of: ":", with: ".")
                  ) else { return nil }
            return TimedLine(
                lineIndex: lineIndex,
                time: minutes * 60 + seconds,
                timestamp: String(line[timestampRange]),
                text: String(line[textRange]).trimmingCharacters(in: .whitespaces)
            )
        }
        guard timed.count >= 6 else { return nil }

        var pairedLineIndices = Set<Int>()
        var translationByLineIndex: [Int: String] = [:]
        var cursor = 0
        while cursor + 1 < timed.count {
            let first = timed[cursor]
            let second = timed[cursor + 1]
            if abs(first.time - second.time) < 0.001,
               !first.text.isEmpty,
               !second.text.isEmpty,
               isChineseText(first.text) != isChineseText(second.text),
               hasLatinLetters(isChineseText(first.text) ? second.text : first.text) {
                // When the Latin-script line looks like romanization (short
                // syllables typical of pinyin or jyutping), the Chinese line
                // is the primary text. Skip pairing so those lines stay as
                // the original and romanization shows via the sidecar path.
                let latinLine = isChineseText(first.text) ? second : first
                let chineseLine = isChineseText(first.text) ? first : second
                if !isRomanizationText(latinLine.text) {
                    pairedLineIndices.insert(chineseLine.lineIndex)
                    translationByLineIndex[chineseLine.lineIndex] = chineseLine.text
                }
                cursor += 2
            } else {
                cursor += 1
            }
        }
        let pairCount = translationByLineIndex.count
        guard pairCount >= 3,
              Double(pairCount) / Double(max(timed.count / 2, 1)) >= 0.6 else {
            return nil
        }

        var original: [String] = []
        var translation: [String] = []
        for (lineIndex, line) in lines.enumerated() {
            if pairedLineIndices.contains(lineIndex) {
                if let translatedText = translationByLineIndex[lineIndex],
                   let match = expression.firstMatch(
                    in: line,
                    range: NSRange(line.startIndex..., in: line)
                   ),
                   let timestampRange = Range(match.range(at: 1), in: line) {
                    translation.append(
                        "\(line[timestampRange])\(translatedText)"
                    )
                }
            } else {
                original.append(line)
                if line.range(
                    of: #"^\s*\[offset\s*:\s*[-+]?\d+\s*\]\s*$"#,
                    options: .regularExpression
                ) != nil {
                    translation.append(line)
                }
            }
        }
        return (original.joined(separator: "\n"), translation.joined(separator: "\n"))
    }

    private static func isChineseText(_ text: String) -> Bool {
        var hasHan = false
        for scalar in text.unicodeScalars {
            let value = Int(scalar.value)
            if (0x3400...0x9FFF).contains(value)
                || (0xF900...0xFAFF).contains(value)
                || (0x20000...0x323AF).contains(value) {
                hasHan = true
            }
            if (0x3040...0x30FF).contains(value)
                || (0xAC00...0xD7AF).contains(value) {
                return false
            }
        }
        return hasHan
    }

    private static func hasLatinLetters(_ text: String) -> Bool {
        text.unicodeScalars.contains {
            (0x41...0x5A).contains(Int($0.value))
                || (0x61...0x7A).contains(Int($0.value))
        }
    }


    /// Returns true when a Latin-script string looks like romanization
    /// (pinyin, jyutping, etc.) rather than a real foreign-language lyric.
    /// Heuristic: at least 3 space-separated tokens and average token length ≤ 5.
    private static func isRomanizationText(_ text: String) -> Bool {
        let words = text
            .components(separatedBy: .whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard words.count >= 3 else { return false }
        // Count only ASCII-letter-bearing tokens to avoid punctuation skewing.
        let letterTokens = words.filter {
            $0.unicodeScalars.contains {
                (0x41...0x5A).contains(Int($0.value)) || (0x61...0x7A).contains(Int($0.value))
            }
        }
        guard !letterTokens.isEmpty else { return false }
        let average = Double(letterTokens.map(\.count).reduce(0, +)) / Double(letterTokens.count)
        return average <= 5.0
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
