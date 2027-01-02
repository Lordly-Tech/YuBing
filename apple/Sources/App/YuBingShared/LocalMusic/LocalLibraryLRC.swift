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
        // Read the offset before removing metadata headers. The offset tag is
        // itself metadata, but its value still needs to be applied to every
        // authored timestamp.
        let source = text as NSString
        let range = NSRange(location: 0, length: source.length)
        let offsetMatch = offset.matches(in: text, range: range).last
        let milliseconds = offsetMatch.flatMap {
            Int64(source.substring(with: $0.range(at: 1)))
        } ?? 0
        guard milliseconds != 0 else {
            return strippingMetadataTags(text)
        }
        let result = NSMutableString(string: strippingMetadataTags(text))
        let stripped = result as String
        let strippedSource = stripped as NSString
        let strippedRange = NSRange(location: 0, length: strippedSource.length)
        for match in timestamps.matches(in: stripped, range: strippedRange).reversed() {
            guard let minutes = Double(strippedSource.substring(with: match.range(at: 2))),
                  let seconds = Double(strippedSource.substring(with: match.range(at: 3)).replacingOccurrences(of: ":", with: ".")) else { continue }
            let adjusted = max(0, minutes * 60 + seconds - Double(milliseconds) / 1000)
            guard adjusted.isFinite else { continue }
            let locale = Locale(identifier: "en_US_POSIX")
            let minute = String(format: "%.0f", locale: locale, floor(adjusted / 60))
            let renderedSeconds = String(format: "%.3f", locale: locale, adjusted.truncatingRemainder(dividingBy: 60))
            let stamp = strippedSource.substring(with: match.range(at: 1)) + minute + ":"
                + (renderedSeconds.count == 5 ? "0" + renderedSeconds : renderedSeconds)
                + strippedSource.substring(with: match.range(at: 4))
            result.replaceCharacters(in: match.range, with: stamp)
        }
        return result as String
    }
    static func plainText(_ text: String) -> String {
        strippingMetadataTags(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Converts enhanced LRC written by tools such as LDDC into the YRC
    /// representation understood by the common lyric parser. Enhanced LRC
    /// stores each word as another square-bracket timestamp on the same line,
    /// for example `[00:10.143]Mckinney[00:11.065]Mejdi`. Ordinary LRC uses
    /// one timestamp per line and is intentionally left untouched.
    static func enhancedYRC(
        from source: String
    ) -> (yrc: String, translatedLRC: String)? {
        let source = strippingMetadataTags(source)
        let lines = source.components(separatedBy: .newlines)
        let parsed = lines.enumerated().compactMap { index, raw -> EnhancedLine? in
            parseEnhancedLine(raw, index: index)
        }
        let primary = parsed.filter { $0.segments.count >= 2 }
        guard !primary.isEmpty else { return nil }

        // A translated line normally has one segment because only its start
        // and end timestamps are authored. Some exporters add an extra
        // marker before trailing punctuation, so accept short lines too while
        // still excluding another word-level lyric line.
        let translationCandidates = parsed.filter {
            $0.segments.count <= 2
        }
        let translationByPrimaryStart = primary.reduce(
            into: [Int: String]()
        ) { result, line in
            guard let candidate = translationCandidates
                .filter({
                    $0.index != line.index
                        && abs($0.start - line.start) <= 0.01
                })
                .first(where: {
                    // A translated line is authored as one line-level cue
                    // while the original enhanced line contains multiple
                    // word cues. Prefer the shorter opposite-script cue so a
                    // two-word original is not mistaken for its own
                    // translation candidate.
                    $0.segments.count < line.segments.count
                        && isChineseText($0.text) != isChineseText(line.text)
                        && normalizedLyricText($0.text)
                            != normalizedLyricText(line.text)
                }) else { return }
            result[line.index] = candidate.text
        }

        let yrc = primary.map { line in
            let startMS = milliseconds(line.start)
            let end = max(line.end, line.start + 0.001)
            let durationMS = max(1, milliseconds(end - line.start))
            let syllables = line.segments.map { segment in
                let segmentStart = milliseconds(segment.start)
                let segmentEnd = max(
                    segment.end,
                    segment.start + 0.001
                )
                let duration = max(1, milliseconds(segmentEnd - segment.start))
                return "(\(segmentStart),\(duration))\(segment.text)"
            }.joined()
            return "[\(startMS),\(durationMS)]\(syllables)"
        }.joined(separator: "\n")

        let translatedLRC = primary.compactMap { line -> String? in
            guard let translation = translationByPrimaryStart[line.index],
                  !translation.trimmingCharacters(in: .whitespacesAndNewlines)
                    .isEmpty else {
                return nil
            }
            return "[\(timestamp(line.start))]\(translation)"
        }.joined(separator: "\n")
        return (yrc, translatedLRC)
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

    private struct EnhancedSegment {
        let start: TimeInterval
        let end: TimeInterval
        let text: String
    }

    private struct EnhancedLine {
        let index: Int
        let start: TimeInterval
        let end: TimeInterval
        let segments: [EnhancedSegment]

        var text: String {
            segments.map(\.text).joined()
        }
    }

    private static func parseEnhancedLine(
        _ raw: String,
        index: Int
    ) -> EnhancedLine? {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = line as NSString
        let range = NSRange(location: 0, length: source.length)
        let matches = squareTimestamp.matches(in: line, range: range)
        guard !matches.isEmpty else { return nil }

        let timestamps: [(range: NSRange, time: TimeInterval)] =
            matches.compactMap { match in
                guard let minutes = Double(
                    source.substring(with: match.range(at: 1))
                ), let seconds = Double(
                    source.substring(with: match.range(at: 2))
                        .replacingOccurrences(of: ":", with: ".")
                ) else { return nil }
                return (
                    match.range,
                    minutes * 60 + seconds
                )
            }
        guard !timestamps.isEmpty else { return nil }

        var segments: [EnhancedSegment] = []
        for (offset, timestamp) in timestamps.enumerated() {
            let textStart = NSMaxRange(timestamp.range)
            let textEnd = offset + 1 < timestamps.count
                ? timestamps[offset + 1].range.location
                : source.length
            guard textEnd >= textStart else { continue }
            let text = source.substring(
                with: NSRange(
                    location: textStart,
                    length: textEnd - textStart
                )
            )
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty else {
                continue
            }
            let nextTime = offset + 1 < timestamps.count
                ? timestamps[offset + 1].time
                : nil
            segments.append(
                EnhancedSegment(
                    start: timestamp.time,
                    end: nextTime ?? timestamp.time,
                    text: text
                )
            )
        }
        guard let first = timestamps.first else { return nil }
        let end = max(
            timestamps.last?.time ?? first.time,
            first.time + 0.001
        )
        return EnhancedLine(
            index: index,
            start: first.time,
            end: end,
            segments: segments
        )
    }

    private static let squareTimestamp = try! NSRegularExpression(
        pattern: #"\[(\d+):(\d+(?:[\.:]\d+)?)\]"#
    )

    private static func milliseconds(_ seconds: TimeInterval) -> Int {
        Int((seconds * 1_000).rounded())
    }

    private static func timestamp(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        let remainder = seconds.truncatingRemainder(dividingBy: 60)
        return String(
            format: "%02d:%06.3f",
            locale: Locale(identifier: "en_US_POSIX"),
            minutes,
            remainder
        )
    }

    private static func normalizedLyricText(_ text: String) -> String {
        text
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: .current
            )
            .unicodeScalars
            // Preserve CJK and other scripts. CharacterSet.alphanumerics is
            // not consistent for Han characters across Apple runtimes, which
            // can collapse a Chinese translation to an empty comparison key.
            .filter {
                !CharacterSet.whitespacesAndNewlines.contains($0)
                    && !CharacterSet.punctuationCharacters.contains($0)
                    && !CharacterSet.symbols.contains($0)
                    && !CharacterSet.controlCharacters.contains($0)
            }
            .map(String.init)
            .joined()
    }

    private static func isChineseText(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let value = Int(scalar.value)
            return (0x3400...0x9FFF).contains(value)
                || (0xF900...0xFAFF).contains(value)
                || (0x20000...0x323AF).contains(value)
        }
    }
}
