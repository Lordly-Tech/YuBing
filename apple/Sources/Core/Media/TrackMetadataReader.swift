import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct TrackMetadataReader {
    static func read(url: URL, id: String, cover: URL?) async -> (LocalTrack, Data?) {
        var track = LocalTrack(id: id, title: url.deletingPathExtension().lastPathComponent)
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        if let duration = try? await asset.load(.duration).seconds, duration.isFinite, duration > 0 {
            track.duration = duration
        }
        let metadata = (try? await asset.load(.commonMetadata)) ?? []
        let otherMetadata = (try? await asset.load(.metadata)) ?? []
        var tags: [String: String] = [:]
        var coverData: Data?
        for item in metadata + otherMetadata {
            if Task.isCancelled { break }
            let identifier = item.identifier?.rawValue ?? ""
            let suffix = (identifier.split(separator: "/").last.map(String.init) ?? "").removingPercentEncoding ?? identifier
            let rawKey = (item.key as? String ?? "")
            let keys = [item.commonKey?.rawValue ?? "", suffix, rawKey].map(normalize)
            if coverData == nil, keys.contains(where: artworkKeys.contains),
               let data = try? await item.load(.dataValue), data.count <= maxArtworkBytes {
                coverData = thumbnail(data)
            } else if keys.contains(where: textKeys.contains),
                      let value = try? await item.load(.stringValue), let value = clean(value) {
                for key in keys where !key.isEmpty && tags[key] == nil { tags[key] = value }
            }
        }
        if url.pathExtension.lowercased() == "flac" {
            let native = FLACMetadata.read(url)
            tags.merge(native.tags) { existing, _ in existing }
            if coverData == nil, let picture = native.picture { coverData = thumbnail(picture) }
        }
        if coverData == nil, let cover,
           let size = try? cover.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maxArtworkBytes,
           let data = try? Data(contentsOf: cover) { coverData = thumbnail(data) }
        func first(_ keys: String...) -> String? { keys.compactMap { tags[$0] }.first }
        track.title = first("title", "tit2", "nam") ?? track.title
        track.artist = first("artist", "author", "tpe1", "art") ?? ""
        // ART is the iTunes track artist atom and aART is the album artist atom.
        track.album = first("albumname", "album", "talb", "alb") ?? ""
        track.albumArtist = first("albumartist", "tpe2", "aart") ?? ""
        track.trackNumber = number(first("tracknumber", "trck", "trkn", "track"))
        track.discNumber = number(first("discnumber", "tpos", "disk", "disc"))
        track.embeddedLyrics = first("lyrics", "unsynchronizedlyrics", "unsynchronizedlyric", "uslt", "lyr", "lyric", "syncedlyrics")
            .flatMap { $0.utf8.count <= LocalLyrics.maximumBytes ? $0 : nil }
        return (track, coverData)
    }

    static let maxArtworkBytes = 20 * 1024 * 1024
    private static let artworkKeys: Set<String> = ["artwork", "apic", "pic", "covr", "picture"]
    private static let textKeys: Set<String> = ["title", "tit2", "nam", "artist", "author", "tpe1", "art", "albumname", "album", "talb", "alb",
        "albumartist", "tpe2", "aart", "tracknumber", "trck", "trkn", "track", "discnumber", "tpos", "disk", "disc", "lyrics",
        "unsynchronizedlyrics", "unsynchronizedlyric", "uslt", "lyr", "lyric", "syncedlyrics"]

    fileprivate static func normalize(_ key: String) -> String { key.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) } }
    fileprivate static func clean(_ text: String) -> String? {
        let result = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        return result.isEmpty ? nil : result
    }
    private static func number(_ value: String?) -> Int? {
        guard let value, let first = value.split(separator: "/").first,
              let number = Int(first.trimmingCharacters(in: .whitespaces)), number > 0 else { return nil }
        return number
    }

    private static func thumbnail(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 750
              ] as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.84] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}

// Core Audio handles FLAC playback. Read its Vorbis comments and front cover when AVFoundation omits them.
private enum FLACMetadata {
    struct Result {
        var tags: [String: String] = [:]
        var picture: Data?
        var hasFrontCover = false
    }

    static func read(_ url: URL) -> Result {
        var result = Result()
        guard let file = try? FileHandle(forReadingFrom: url) else { return result }
        defer { try? file.close() }
        guard let signature = try? file.read(upToCount: 4), signature == Data([0x66, 0x4c, 0x61, 0x43]) else { return result }
        var scanned = 4
        while scanned < 32 * 1024 * 1024, !Task.isCancelled,
              let header = try? file.read(upToCount: 4), header.count == 4 {
            let bytes = Array(header)
            let kind = bytes[0] & 0x7F
            let size = Int(bytes[1]) << 16 | Int(bytes[2]) << 8 | Int(bytes[3])
            scanned += size + 4
            do {
                if size > 0, (kind == 4 && size <= 2 * 1024 * 1024) || (kind == 6 && size <= TrackMetadataReader.maxArtworkBytes && !result.hasFrontCover) {
                    guard let data = try file.read(upToCount: size), data.count == size else { break }
                    if kind == 4 { result.tags.merge(comments(data)) { first, _ in first } }
                    else if let (type, picture) = image(data), type == 3 || result.picture == nil {
                        result.picture = picture
                        result.hasFrontCover = type == 3
                    }
                } else { try file.seek(toOffset: UInt64(scanned)) }
            } catch { break }
            if bytes[0] & 0x80 != 0 { break }
        }
        return result
    }

    private static func comments(_ data: Data) -> [String: String] {
        var reader = ByteReader(data: data, littleEndian: true)
        guard reader.readField() != nil, let count = reader.readNumber() else { return [:] }
        var result: [String: String] = [:]
        for _ in 0..<min(count, 4_096) {
            guard let field = reader.readField() else { break }
            guard let text = String(data: field, encoding: .utf8), let equal = text.firstIndex(of: "=") else { continue }
            let key = TrackMetadataReader.normalize(String(text[..<equal]))
            if let value = TrackMetadataReader.clean(String(text[text.index(after: equal)...])), result[key] == nil { result[key] = value }
        }
        return result
    }

    private static func image(_ data: Data) -> (Int, Data)? {
        var reader = ByteReader(data: data, littleEndian: false)
        guard let type = reader.readNumber(), let mime = reader.readField(), mime != Data("-->".utf8), reader.readField() != nil else { return nil }
        for _ in 0..<4 { guard reader.readNumber() != nil else { return nil } }
        guard let bytes = reader.readField(), !bytes.isEmpty else { return nil }
        return (type, bytes)
    }

    private struct ByteReader {
        let data: Data
        let littleEndian: Bool
        var offset = 0

        mutating func readNumber() -> Int? {
            guard offset <= data.count - 4 else { return nil }
            var value: Int = 0
            for i in 0..<4 { value = (value << 8) | Int(data[offset + (littleEndian ? 3 - i : i)]) }
            offset += 4
            return value
        }

        mutating func readField() -> Data? {
            guard let count = readNumber(), count <= data.count - offset else { return nil }
            defer { offset += count }
            return data.subdata(in: offset..<(offset + count))
        }
    }
}
