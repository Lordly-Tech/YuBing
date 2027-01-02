import Foundation

/// Parses subtitle formats commonly exported alongside local music. Subtitle
/// files provide line timing only, so they remain line-synchronised and never
/// receive invented word timings.
nonisolated enum LocalSubtitleParser {
    static func parse(
        _ source: String,
        format: LocalLyricsDocument.Format
    ) -> [LyricLine] {
        switch format {
        case .srt:
            parseSRT(source)
        case .ass:
            parseASS(source)
        case .ttml, .yrc, .lrc, .eslrc, .txt:
            []
        }
    }

    private static func parseSRT(_ source: String) -> [LyricLine] {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        return normalized
            .components(separatedBy: "\n\n")
            .compactMap { block in
                let rows = block
                    .components(separatedBy: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                guard let timingIndex = rows.firstIndex(where: {
                    $0.range(
                        of: #"^\s*\d{1,2}:\d{2}:\d{2}[,.]\d{1,3}\s*-->\s*\d{1,2}:\d{2}:\d{2}[,.]\d{1,3}"#,
                        options: .regularExpression
                    ) != nil
                }) else {
                    return nil
                }
                let timing = rows[timingIndex]
                let parts = timing.components(separatedBy: "-->")
                guard parts.count == 2,
                      let start = parseSRTTime(parts[0]),
                      let end = parseSRTTime(parts[1]),
                      end >= start else {
                    return nil
                }
                let text = rows
                    .dropFirst(timingIndex + 1)
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n")
                guard !text.isEmpty else { return nil }
                return LyricLine(
                    time: start,
                    duration: max(end - start, 0.001),
                    explicitEndTime: end,
                    timingKind: .precise,
                    text: text
                )
            }
            .sorted { $0.time < $1.time }
    }

    private static func parseASS(_ source: String) -> [LyricLine] {
        source
            .components(separatedBy: .newlines)
            .compactMap { rawLine -> LyricLine? in
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                guard line.range(
                    of: #"^Dialogue:"#,
                    options: [.regularExpression, .caseInsensitive]
                ) != nil else {
                    return nil
                }
                guard let colon = line.firstIndex(of: ":") else { return nil }
                let payload = line[line.index(after: colon)...]
                    .trimmingCharacters(in: .whitespaces)
                let fields = payload.split(
                    separator: ",",
                    maxSplits: 9,
                    omittingEmptySubsequences: false
                )
                guard fields.count == 10,
                      let start = parseASSTime(String(fields[1])),
                      let end = parseASSTime(String(fields[2])),
                      end >= start else {
                    return nil
                }
                let text = stripASSOverrides(
                    String(fields[9])
                        .replacingOccurrences(of: "\\N", with: "\n")
                        .replacingOccurrences(of: "\\n", with: "\n")
                )
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines)
                    .isEmpty else {
                    return nil
                }
                return LyricLine(
                    time: start,
                    duration: max(end - start, 0.001),
                    explicitEndTime: end,
                    timingKind: .precise,
                    text: text
                )
            }
            .sorted { $0.time < $1.time }
    }

    private static func parseSRTTime(_ value: String) -> TimeInterval? {
        let parts = value
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
            .split(separator: ":")
        guard parts.count == 3,
              let hours = Double(parts[0]),
              let minutes = Double(parts[1]),
              let seconds = Double(parts[2]) else {
            return nil
        }
        return hours * 3_600 + minutes * 60 + seconds
    }

    private static func parseASSTime(_ value: String) -> TimeInterval? {
        let parts = value
            .trimmingCharacters(in: .whitespaces)
            .split(separator: ":")
        guard parts.count == 3,
              let hours = Double(parts[0]),
              let minutes = Double(parts[1]),
              let seconds = Double(parts[2]) else {
            return nil
        }
        return hours * 3_600 + minutes * 60 + seconds
    }

    private static func stripASSOverrides(_ value: String) -> String {
        value.replacingOccurrences(
            of: #"\{[^}]*\}"#,
            with: "",
            options: .regularExpression
        )
    }
}
