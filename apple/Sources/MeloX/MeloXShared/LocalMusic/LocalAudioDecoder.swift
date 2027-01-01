import Foundation
import YBAudio

enum LocalAudioDecoder {
    static let directExtensions: Set<String> = [
        "aac", "aif", "aiff", "aifc", "caf", "flac", "m4a", "m4b",
        "m4r", "mp3", "mp4", "wav", "wave", "alac"
    ]
    static let oggExtensions: Set<String> = ["ogg", "oga", "opus"]
    static let additionalExtensions = oggExtensions.union([
        "ape", "wma", "asf", "dsf", "dff",
        "dsd", "au", "snd", "wv", "wavpack", "tta", "mpc", "mp+",
        "mpp", "tak", "aifc", "mka", "ac3", "eac3", "dts"
    ])
    static let dsdExtensions: Set<String> = ["dsf", "dff", "dsd"]

    static func decodeIfNeeded(_ source: URL, into directory: URL) async throws -> URL {
        let ext = source.pathExtension.lowercased()
        guard additionalExtensions.contains(ext),
              !directExtensions.contains(ext) else { return source }
        let values = try source.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        guard let size = values.fileSize, size > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let modified = values.contentModificationDate?.timeIntervalSince1970 ?? 0
        let key = "\(source.lastPathComponent)-\(size)-\(modified)" + (oggExtensions.contains(ext) ? "-tags-v2" : "")
        let name = "decoded-\(key.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }).flac"
        let output = directory.appending(path: name)
        if FileManager.default.fileExists(atPath: output.path) { return output }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appending(path: ".decode-\(UUID().uuidString).flac")
        let result = await Task.detached(priority: .userInitiated) {
            source.path.withCString { input in
                temporary.path.withCString { destination in
                    yb_convert(input, destination, nil, nil)
                }
            }
        }.value
        defer { try? FileManager.default.removeItem(at: temporary) }
        let decodedAttributes = try? FileManager.default.attributesOfItem(atPath: temporary.path)
        let decodedSize = (decodedAttributes?[.size] as? NSNumber)?.int64Value ?? 0
        guard result >= 0,
              decodedSize > 0 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if FileManager.default.fileExists(atPath: output.path) { return output }
        do {
            try FileManager.default.moveItem(at: temporary, to: output)
        } catch where FileManager.default.fileExists(atPath: output.path) {
            return output
        }
        return output
    }

    static func metadata(_ url: URL) -> (duration: Double, title: String?, artist: String?, album: String?)? {
        var duration = 0.0
        var title = [CChar](repeating: 0, count: 2048)
        var artist = [CChar](repeating: 0, count: 2048)
        var album = [CChar](repeating: 0, count: 2048)
        let result = url.path.withCString {
            yb_probe($0, &duration, &title, Int32(title.count), &artist, Int32(artist.count), &album, Int32(album.count))
        }
        guard result >= 0 else { return nil }
        func string(_ buffer: [CChar]) -> String? {
            let value = String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        return (duration, string(title), string(artist), string(album))
    }

    static func audioInfo(_ url: URL) -> LocalAudioInfo? {
        var sampleRate: Int32 = 0
        var bitDepth: Int32 = 0
        var bitrate: Int64 = 0
        var isDSD: Int32 = 0
        var isLossless: Int32 = 0
        let result = url.path.withCString {
            yb_probe_audio_info($0, &sampleRate, &bitDepth, &bitrate, &isDSD, &isLossless)
        }
        guard result >= 0 else { return nil }
        return LocalAudioInfo(
            sampleRate: sampleRate > 0 ? Int(sampleRate) : nil,
            bitDepth: bitDepth > 0 ? Int(bitDepth) : nil,
            bitrate: bitrate > 0 ? Int(bitrate) : nil,
            isDSD: isDSD != 0,
            isLossless: isLossless != 0
        )
    }
}

nonisolated struct LocalAudioInfo: Codable, Equatable, Sendable {
    let sampleRate: Int?
    let bitDepth: Int?
    let bitrate: Int?
    let isDSD: Bool
    let isLossless: Bool?

    var isHiRes: Bool {
        isDSD || (isLossless == true && ((sampleRate ?? 0) > 44_100 || (bitDepth ?? 0) > 16))
    }

    var specificationText: String {
        if isDSD, let sampleRate, sampleRate >= 2_822_400 {
            let multiple = sampleRate / 44_100
            return "DSD\(multiple)"
        }
        let rate = sampleRate.map { value in
            value.isMultiple(of: 1_000)
                ? "\(value / 1_000) kHz"
                : String(format: "%.1f kHz", Double(value) / 1_000)
        }
        let depth = bitDepth.map { "\($0)-bit" }
        return [depth, rate].compactMap { $0 }.joined(separator: " · ")
    }
}

nonisolated struct TrackAudioDetails: Equatable, Sendable {
    enum Quality: String, Sendable {
        case hq = "HQ"
        case sq = "SQ"
        case hr = "HR"
    }

    let format: String
    let info: LocalAudioInfo?

    // Servers may report only a container. In particular, M4A can contain AAC or ALAC.
    static func losslessHint(for format: String) -> Bool? {
        switch format.lowercased() {
        case "flac", "alac", "wav", "wave", "aif", "aiff", "ape", "tta", "tak", "wv", "wavpack": true
        case "aac", "mp3", "opus", "mpc", "mp+", "mpp", "ac3", "eac3": false
        default: nil
        }
    }

    var quality: Quality? {
        if info?.isHiRes == true { return .hr }
        if let lossless = info?.isLossless { return lossless ? .sq : .hq }
        if LocalAudioDecoder.dsdExtensions.contains(format.lowercased()) { return .hr }
        return Self.losslessHint(for: format).map { $0 ? .sq : .hq }
    }

    var accessibilityText: String {
        [format.uppercased(), quality?.rawValue, info?.specificationText]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
