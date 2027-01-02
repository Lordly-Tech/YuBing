import Foundation

/// Adapts local LRC input before the existing lyric parser runs. Positive LRC
/// offset advances lyrics (the timestamp becomes timestamp - offset).
nonisolated enum LocalLibraryLRC {
    // Non-timestamp LRC metadata header tags – strip before parsing so that
    // tool banners like [tool:LDDC v0.9.2 ...] never appear as lyric lines.
    private static let metadataTagPattern = #"(?im)^\s*\[(?:ar|al|ti|by|offset|length|re|ve|tool|id|hash|sign|qq|total|editor|lrctype|lrcid|neteaseauthor)\s*:[^\]]*\]\s*$"#

    static func strippingMetadataTags(_ text: String) -> String {
        text.replacingOccurrences(of: metadataTagPattern, with: "", options: .regularExpression)
    }

    private static let offset = try! NSRegularExpression(pattern: #"(?im)^\s*\[offset\s*:\s*([+-]?\d+)\s*\]\s*$"#)
    private static let timestamps = try! NSRegularExpression(pattern: #"(\[|<)(\d+):(\d+(?:[\.:]\d+)?)(\]|>)"#)
    static func applyingOffset(to text: String) -> String {
        // Strip known metadata headers first so they never reach the parser.
        let text = strippingMetadataTags(text)
        let source = text as NSString
        let range = NSRange(location: 0, length: source.length)
        guard let match = offset.matches(in: text, range: range).last,
              let milliseconds = Int64(source.substring(with: match.range(at: 1))), milliseconds != 0 else { return text }
        let result = NSMutableString(string: text)
        for match in timestamps.matches(in: text, range: range).reversed() {
            guard let minutes = Double(source.substring(with: match.range(at: 2))),
                  let seconds = Double(source.substring(with: match.range(at: 3)).replacingOccurrences(of: ":", with: ".")) else { continue }
            let adjusted = max(0, minutes * 60 + seconds - Double(milliseconds) / 1000)
            guard adjusted.isFinite else { continue }
            let locale = Locale(identifier: "en_US_POSIX")
            let minute = String(format: "%.0f", locale: locale, floor(adjusted / 60))
            let renderedSeconds = String(format: "%.3f", locale: locale, adjusted.truncatingRemainder(dividingBy: 60))
            let stamp = source.substring(with: match.range(at: 1)) + minute + ":"
                + (renderedSeconds.count == 5 ? "0" + renderedSeconds : renderedSeconds)
                + source.substring(with: match.range(at: 4))
            result.replaceCharacters(in: match.range, with: stamp)
        }
        return result as String
    }
    static func plainText(_ text: String) -> String {
        strippingMetadataTags(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let wordTimestamp = try! NSRegularExpression(pattern: #"<(\d+):(\d+(?:[.:]\d{1,3})?)>"#)

    static func resolvingEnhancedTiming(_ line: LyricLine) -> LyricLine {
        guard line.timingKind == .lineSynchronized else { return line }
        let source = line.text as NSString
        let range = NSRange(location: 0, length: source.length)
        let matches = wordTimestamp.matches(in: line.text, range: range)
        guard !matches.isEmpty else { return line }
        let marks = matches.compactMap { match -> (range: NSRange, time: TimeInterval)? in
            guard let minutes = Double(source.substring(with: match.range(at: 1))),
                  let seconds = Double(source.substring(with: match.range(at: 2)).replacingOccurrences(of: ":", with: ".")) else { return nil }
            return (match.range, minutes * 60 + seconds)
        }
        let tail = marks.last.flatMap { mark -> TimeInterval? in
            guard NSMaxRange(mark.range) == source.length, mark.time > line.time,
                  marks.allSatisfy({ m in m.time <= mark.time }) else { return nil }
            return mark.time
        }
        let explicitEnd = tail ?? line.explicitEndTime
        let end = explicitEnd ?? max(line.time + (line.duration ?? 2), marks.last?.time ?? 0)
        var syllables: [LyricSyllable] = []
        if let first = marks.first, first.range.location > 0 {
            syllables.append(LyricSyllable(text: source.substring(to: first.range.location), startTime: line.time,
                                          endTime: min(max(first.time, line.time), end)))
        }
        for (index, mark) in marks.enumerated() {
            let startIndex = NSMaxRange(mark.range)
            let next = marks.indices.contains(index + 1) ? marks[index + 1] : nil
            let endIndex = next?.range.location ?? source.length
            guard endIndex > startIndex else { continue }
            let startTime = min(max(mark.time, line.time), end)
            let endTime = min(max(next?.time ?? end, startTime), end)
            syllables.append(LyricSyllable(text: source.substring(with: NSRange(location: startIndex, length: endIndex - startIndex)),
                                          startTime: startTime, endTime: endTime))
        }
        let text = wordTimestamp.stringByReplacingMatches(in: line.text, range: range, withTemplate: "")
        return LyricLine(id: line.id, time: line.time, duration: end - line.time, explicitEndTime: explicitEnd,
                         timingKind: .lineSynchronized, text: text, syllables: syllables, romanization: line.romanization,
                         romanizationSyllables: line.romanizationSyllables, translation: line.translation,
                         agent: line.agent, backgroundVocal: line.backgroundVocal)
    }
}
