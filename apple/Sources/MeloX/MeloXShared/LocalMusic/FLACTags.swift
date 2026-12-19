import Foundation

/// Reads FLAC metadata blocks without decoding the audio stream.
nonisolated struct FLACTags {
    private(set) var comments: [String: String] = [:]
    private(set) var artwork: Data?
    private var artworkIsFrontCover = false

    subscript(_ name: String) -> String? { comments[name.uppercased()] }

    var lyrics: String? { lyricCandidates.first }

    var lyricCandidates: [String] {
        ["SYNCEDLYRICS", "SYNCHRONIZEDLYRICS", "LYRICS", "UNSYNCEDLYRICS", "UNSYNCED LYRICS", "LYRIC"]
            .compactMap { self[$0] }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    static func read(from url: URL, includeArtwork: Bool = false) throws -> Self {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard var signature = try file.read(upToCount: 4), signature.count == 4 else { return Self() }
        if signature.starts(with: [0x49, 0x44, 0x33]),
           let tail = try file.read(upToCount: 6), tail.count == 6 {
            let digits = tail.suffix(4)
            guard digits.allSatisfy({ $0 < 128 }) else { return Self() }
            let size = digits.reduce(0) { ($0 << 7) | Int($1) }
            try file.seek(toOffset: UInt64(10 + size + (tail[1] & 0x10 == 0 ? 0 : 10)))
            signature = try file.read(upToCount: 4) ?? Data()
        }
        guard signature == Data("fLaC".utf8) else { return Self() }
        var result = Self()
        let maximumMetadataBytes: UInt64 = 128 * 1024 * 1024
        let metadataStart = try file.offset()
        for _ in 0..<4096 {
            guard let header = try file.read(upToCount: 4), header.count == 4 else { break }
            let size = (Int(header[1]) << 16) | (Int(header[2]) << 8) | Int(header[3])
            let type = header[0] & 0x7f
            let end = try file.offset() + UInt64(size)
            guard end - metadataStart <= maximumMetadataBytes else { break }
            if (type == 4 && size <= 4 * 1024 * 1024) || (includeArtwork && type == 6) {
                guard let block = try file.read(upToCount: size), block.count == size else { break }
                if type == 4 { result.readComments(block, includeArtwork: includeArtwork) }
                if type == 6 { result.readPicture(block) }
            } else {
                try file.seek(toOffset: end)
            }
            if header[0] & 0x80 != 0 { break }
        }
        return result
    }

    private mutating func readComments(_ data: Data, includeArtwork: Bool) {
        var cursor = Cursor(data: data)
        guard let vendorBytes = cursor.number(littleEndian: true), cursor.skip(vendorBytes),
              let count = cursor.number(littleEndian: true), count <= cursor.remaining / 4 else { return }
        for _ in 0..<count {
            guard let length = cursor.number(littleEndian: true), let field = cursor.bytes(length) else { return }
            guard let entry = String(data: field, encoding: .utf8), let separator = entry.firstIndex(of: "=") else { continue }
            let key = entry[..<separator].uppercased()
            let value = String(entry[entry.index(after: separator)...])
            if key == "METADATA_BLOCK_PICTURE" {
                if includeArtwork, let picture = Data(base64Encoded: value) { readPicture(picture) }
            } else if key == "COVERART" {
                if includeArtwork, artwork == nil { artwork = Data(base64Encoded: value) }
            } else if comments[key] == nil || comments[key]?.isEmpty == true {
                comments[key] = value
            }
        }
    }

    private mutating func readPicture(_ data: Data) {
        var cursor = Cursor(data: data)
        guard let type = cursor.number(), !artworkIsFrontCover,
              artwork == nil || type == 3,
              let mimeLength = cursor.number(), let mime = cursor.bytes(mimeLength), mime != Data("-->".utf8),
              let descriptionLength = cursor.number(), cursor.skip(descriptionLength), cursor.skip(16),
              let length = cursor.number(), length > 0, let picture = cursor.bytes(length) else { return }
        artwork = picture
        artworkIsFrontCover = type == 3
    }

    private struct Cursor {
        let data: Data
        private var position = 0
        var remaining: Int { data.count - position }

        init(data: Data) { self.data = data }

        mutating func skip(_ count: Int) -> Bool {
            guard count >= 0, count <= remaining else { return false }
            position += count
            return true
        }

        mutating func bytes(_ count: Int) -> Data? {
            let start = position
            guard skip(count) else { return nil }
            return data.subdata(in: start..<position)
        }

        mutating func number(littleEndian: Bool = false) -> Int? {
            let start = position
            guard skip(4) else { return nil }
            if littleEndian {
                return (0..<4).reduce(0) { $0 | (Int(data[start + $1]) << (8 * $1)) }
            }
            return (0..<4).reduce(0) { ($0 << 8) | Int(data[start + $1]) }
        }
    }
}
