import CoreFoundation
import Foundation

struct LocalLyrics: Equatable, Sendable {
    var timed: [LyricLine] = []
    var plain: String = ""

    var isEmpty: Bool { timed.isEmpty && plain.isEmpty }
    static let formats: Set<String> = ["lrc", "yrc", "ttml", "txt"]
    static let maximumBytes = 512 * 1024

    static func readText(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: maximumBytes + 1) ?? Data()
        guard data.count <= maximumBytes, let text = decode(data) else { throw LocalFileError.lyricsUnreadable }
        return text
    }

    static func decode(_ data: Data) -> String? {
        let bytes = Array(data.prefix(3))
        if bytes.starts(with: [0xFF, 0xFE]) || bytes.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        if let text = String(data: data, encoding: .utf8) { return text.trimmingCharacters(in: .init(charactersIn: "\u{FEFF}")) }
        let code = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String(data: data, encoding: String.Encoding(rawValue: code))
            ?? String(data: data, encoding: .shiftJIS)
    }

    static func parse(_ source: String, format: String? = nil, translation: String = "", romanization: String = "") -> Self {
        let source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, source.utf8.count <= maximumBytes else { return Self() }
        let isXML = format == "ttml" || source.hasPrefix("<?xml") || source.hasPrefix("<tt")
        if isXML {
            guard !source.localizedCaseInsensitiveContains("<!DOCTYPE"),
                  !source.localizedCaseInsensitiveContains("<!ENTITY") else { return Self() }
            return Self(timed: TTMLLyricParser.parse(source))
        }
        let hasYRC = format == "yrc" || source.range(of: #"(?m)^\[\d+,\d+\]"#, options: .regularExpression) != nil
        let original = LyricParser.parse(
            yrc: hasYRC ? source : "", lrc: hasYRC ? "" : source,
            translatedLRC: translation, romanizedLRC: romanization
        )
        if !original.isEmpty {
            let shift = lrcOffset(source)
            return Self(timed: original.map { adjust($0, shift: shift) })
        }
        // Skip LRC headers when an imported text file contains only unsynchronized lyrics.
        let plain = source.split(separator: "\n", omittingEmptySubsequences: false).filter {
            $0.range(of: #"^\[[A-Za-z]+:.*\]\s*$"#, options: .regularExpression) == nil
        }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return Self(plain: plain)
    }

    private static func lrcOffset(_ source: String) -> TimeInterval {
        guard let match = source.range(of: #"(?im)^\[offset:\s*[+-]?\d+\s*\]"#, options: .regularExpression),
              let colon = source[match].firstIndex(of: ":"),
              let ms = Double(source[source.index(after: colon)..<source.index(before: match.upperBound)]
                .trimmingCharacters(in: .whitespaces)) else { return 0 }
        // LRC positive offsets display the lyrics earlier.
        return -min(max(ms, -600_000), 600_000) / 1000
    }

    private static let wordMark = try! NSRegularExpression(pattern: #"<(\d{1,4}):(\d{1,2}(?:[.:]\d{1,3})?)>"#)

    private static func adjust(_ line: LyricLine, shift: TimeInterval) -> LyricLine {
        let text = line.text as NSString
        let matches = wordMark.matches(in: line.text, range: NSRange(location: 0, length: text.length))
        let words = matches.compactMap { match -> (start: TimeInterval, endIndex: Int, markerIndex: Int)? in
            guard let minutes = Double(text.substring(with: match.range(at: 1))),
                  let seconds = Double(text.substring(with: match.range(at: 2)).replacingOccurrences(of: ":", with: ".")) else { return nil }
            return (minutes * 60 + seconds, NSMaxRange(match.range), match.range.location)
        }
        var syllables = line.syllables
        if !words.isEmpty {
            if let first = words.first, first.markerIndex > 0 {
                syllables.append(LyricSyllable(text: text.substring(to: first.markerIndex), startTime: line.time,
                                              endTime: max(line.time, first.start)))
            }
            for (i, word) in words.enumerated() {
                let next = words.indices.contains(i + 1) ? words[i + 1] : nil
                let end = next?.markerIndex ?? text.length
                guard end > word.endIndex else { continue }
                let value = text.substring(with: NSRange(location: word.endIndex, length: end - word.endIndex))
                let last = min(line.time + (line.duration ?? 2), word.start + 1.1)
                syllables.append(LyricSyllable(text: value, startTime: word.start,
                                              endTime: max(word.start + 0.05, next?.start ?? last)))
            }
        }
        guard shift != 0 || !words.isEmpty else { return line }
        func shifted(_ words: [LyricSyllable]) -> [LyricSyllable] {
            words.map { LyricSyllable(text: $0.text, startTime: max(0, $0.startTime + shift), endTime: max(0, $0.endTime + shift)) }
        }
        let duration = line.duration.map { max(0, $0 + min(0, line.time + shift)) }
        let cleanText = words.isEmpty ? line.text : wordMark.stringByReplacingMatches(in: line.text,
            range: NSRange(location: 0, length: text.length), withTemplate: "")
        return LyricLine(id: line.id, time: max(0, line.time + shift), duration: duration,
                         timingKind: words.isEmpty ? line.timingKind : .precise,
                         text: cleanText, syllables: shifted(syllables), romanization: line.romanization,
                         romanizationSyllables: shifted(line.romanizationSyllables),
                         translation: line.translation, agent: line.agent, backgroundVocal: line.backgroundVocal)
    }
}
