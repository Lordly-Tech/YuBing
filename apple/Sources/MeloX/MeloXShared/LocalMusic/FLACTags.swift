import Foundation
import ImageIO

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

    // STREAMINFO contains the sample format, sample count and the PCM checksum.
    // Cover art and Vorbis comment edits do not change this part of the stream.
    static func audioIdentity(from file: FileHandle) throws -> Data? {
        guard try skipSignature(file),
              let header = try file.read(upToCount: 4), header.count == 4,
              header[0] & 0x7f == 0, header.suffix(3).elementsEqual([0, 0, 34]),
              let info = try file.read(upToCount: 34), info.count == 34,
              info.suffix(16).contains(where: { $0 != 0 }) else { return nil }
        return Data(info.dropFirst(10))
    }

    static func read(from url: URL, includeArtwork: Bool = false) throws -> Self {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard try skipSignature(file) else { return Self() }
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

    private static func skipSignature(_ file: FileHandle) throws -> Bool {
        guard var signature = try file.read(upToCount: 4), signature.count == 4 else { return false }
        if signature.starts(with: [0x49, 0x44, 0x33]),
           let tail = try file.read(upToCount: 6), tail.count == 6 {
            let digits = tail.suffix(4)
            guard digits.allSatisfy({ $0 < 128 }) else { return false }
            let size = digits.reduce(0) { ($0 << 7) | Int($1) }
            try file.seek(toOffset: UInt64(10 + size + (tail[1] & 0x10 == 0 ? 0 : 10)))
            signature = try file.read(upToCount: 4) ?? Data()
        }
        return signature == Data("fLaC".utf8)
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

extension FLACTags {
    // Preserve the raw Vorbis field list. Converting it to a dictionary would
    // discard additional artists and translated lyrics with duplicate keys.
    static func writeCopy(from source: URL, to destination: URL,
                          changes: [String: String], artwork: Data?) throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let corrupt = CocoaError(.fileReadCorruptFile)
        guard try skipSignature(input) else { throw corrupt }
        let start = try input.offset()
        guard start <= 128 * 1024 * 1024 else { throw corrupt }
        try input.seek(toOffset: 0)
        guard let prefix = try input.read(upToCount: Int(start)), prefix.count == Int(start) else { throw corrupt }
        try prefix.write(to: destination, options: .withoutOverwriting)
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        try output.seek(toOffset: start)

        func emit(_ type: UInt8, _ payload: Data, last: Bool = false) throws {
            guard payload.count <= 0xffffff else { throw CocoaError(.fileWriteUnknown) }
            var header = Data([type | (last ? 0x80 : 0)])
            header.append(word(payload.count).suffix(3))
            try output.write(contentsOf: header)
            try output.write(contentsOf: payload)
        }

        var comments: Data?
        var last = false
        for index in 0..<4096 {
            guard let header = try input.read(upToCount: 4), header.count == 4 else { throw corrupt }
            let type = header[0] & 0x7f
            let count = header.dropFirst().reduce(0) { $0 * 256 + Int($1) }
            guard try input.offset() - start + UInt64(count) <= 128 * 1024 * 1024,
                  index > 0 ? type != 0 : (type == 0 && count == 34), type != 127 else { throw corrupt }
            let payload = count == 0 ? Data() : try input.read(upToCount: count) ?? Data()
            guard payload.count == count else { throw corrupt }
            if type == 4 {
                guard comments == nil, count <= 4 * 1024 * 1024 else { throw corrupt }
                comments = payload
            } else if type == 6, artwork != nil, payload.starts(with: [0, 0, 0, 3]) {
                // The selected front cover replaces this block. Keep back covers and booklets.
            } else {
                try emit(type, payload)
            }
            last = header[0] & 0x80 != 0
            if last { break }
        }
        guard last else { throw corrupt }
        let updated = try editedComments(comments, changes: changes, replaceCover: artwork != nil)
        guard updated.count <= 4 * 1024 * 1024 else { throw CocoaError(.fileWriteUnknown) }
        try emit(4, updated, last: artwork == nil)
        if let artwork { try emit(6, pictureBlock(artwork), last: true) }

        // The compressed frames are copied verbatim, regardless of track length.
        let audioStart = try input.offset()
        let fileEnd = try input.seekToEnd()
        guard fileEnd > audioStart else { throw corrupt }
        try input.seek(toOffset: audioStart)
        while let bytes = try input.read(upToCount: 1024 * 1024), !bytes.isEmpty {
            try Task.checkCancellation()
            try output.write(contentsOf: bytes)
        }
        guard try input.offset() == fileEnd else { throw corrupt }
        try output.synchronize()
        let verified = try read(from: destination, includeArtwork: artwork != nil)
        guard verified.lyricCandidates == (try read(from: source)).lyricCandidates,
              artwork == nil || verified.artwork == artwork else { throw corrupt }
        for (key, value) in changes {
            guard (verified[key] ?? "") == value else { throw corrupt }
        }
    }

    private static func word(_ value: Int, little: Bool = false) -> Data {
        let number = UInt32(value)
        return withUnsafeBytes(of: little ? number.littleEndian : number.bigEndian) { Data($0) }
    }

    private static func editedComments(_ existing: Data?, changes: [String: String], replaceCover: Bool) throws -> Data {
        let empty = Data(repeating: 0, count: 8)
        var cursor = Cursor(data: existing ?? empty)
        let corrupt = CocoaError(.fileReadCorruptFile)
        guard let length = cursor.number(littleEndian: true), let vendor = cursor.bytes(length),
              let count = cursor.number(littleEndian: true), count <= cursor.remaining / 4 else { throw corrupt }
        var fields = Data()
        var fieldCount = 0
        func keep(_ field: Data) {
            fields.append(word(field.count, little: true))
            fields.append(field)
            fieldCount += 1
        }
        for _ in 0..<count {
            guard let size = cursor.number(littleEndian: true), let field = cursor.bytes(size) else { throw corrupt }
            if let separator = field.firstIndex(of: 61) {
                let key = String(decoding: field[..<separator], as: UTF8.self).uppercased()
                if changes[key] != nil || (key == "ALBUM ARTIST" && changes["ALBUMARTIST"] != nil) { continue }
                if replaceCover {
                    if key == "COVERART" || key == "COVERARTMIME" { continue }
                    if key == "METADATA_BLOCK_PICTURE",
                       let image = Data(base64Encoded: Data(field[(separator + 1)...])),
                       image.starts(with: [0, 0, 0, 3]) { continue }
                }
            }
            keep(field)
        }
        for (key, value) in changes.sorted(by: { $0.key < $1.key }) where !value.isEmpty {
            keep(Data("\(key)=\(value)".utf8))
        }
        var result = word(vendor.count, little: true)
        result.append(vendor)
        result.append(word(fieldCount, little: true))
        result.append(fields)
        if let tail = cursor.bytes(cursor.remaining) { result.append(tail) }
        return result
    }

    private static func pictureBlock(_ jpeg: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw CocoaError(.fileReadCorruptFile) }
        let mime = Data("image/jpeg".utf8)
        var block = word(3)
        block.append(word(mime.count))
        block.append(mime)
        for value in [0, image.width, image.height, 24, 0, jpeg.count] { block.append(word(value)) }
        block.append(jpeg)
        return block
    }
}
