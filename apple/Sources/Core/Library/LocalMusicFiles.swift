import CryptoKit
import Foundation

struct LibraryPaths: Sendable {
    let library: URL
    let support: URL
    let artwork: URL

    init(fileManager: FileManager = .default) {
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let applicationSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        library = documents.appendingPathComponent("YuBing Library", isDirectory: true)
        support = applicationSupport.appendingPathComponent("YuBing Music", isDirectory: true)
        artwork = caches.appendingPathComponent("YuBing Artwork", isDirectory: true)
    }

    init(library: URL, support: URL, artwork: URL) {
        self.library = library
        self.support = support
        self.artwork = artwork
    }

    var preferences: URL { support.appendingPathComponent("library.json") }
    var metadata: URL { support.appendingPathComponent("track-index-v1.json") }
    var attachedLyrics: URL { support.appendingPathComponent("Lyrics", isDirectory: true) }

    func trackURL(_ path: String) throws -> URL { try LocalMusicFiles.safeURL(path, in: library) }
    func artworkURL(_ key: String) -> URL { artwork.appendingPathComponent(key).appendingPathExtension("jpg") }
}

enum LocalFileError: LocalizedError {
    case invalidPath, missingFile, noSupportedMusic, lyricsUnreadable, lyricsEmpty, audioUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidPath: String(localized: "无法访问这个文件位置。")
        case .missingFile: String(localized: "本地文件已移动或删除。")
        case .noSupportedMusic: String(localized: "没有找到可导入的音频。请选择 MP3、M4A、AAC、FLAC、WAV、AIFF 或 CAF 文件，或包含这些文件的文件夹。")
        case .lyricsUnreadable: String(localized: "无法读取歌词文件。请选择有效的 LRC、YRC、TTML 或 TXT 文件。")
        case .lyricsEmpty: String(localized: "这个文件没有可显示的歌词。")
        case .audioUnavailable: String(localized: "这个音频无法播放。文件可能已损坏，或使用了系统不支持的编码。")
        }
    }
}

// Containment, recursive discovery and sibling artwork follow MeloX Desktop's LocalLibraryFiles.
enum LocalMusicFiles {
    static let audioExtensions: Set<String> = ["mp3", "m4a", "m4b", "aac", "flac", "alac", "wav", "wave", "aif", "aiff", "aifc", "caf"]
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "webp"]
    static let fileKeys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]

    static func resolved(_ url: URL) -> URL { url.resolvingSymlinksInPath().standardizedFileURL }

    static func relativePath(_ file: URL, in root: URL) -> String? {
        let base = resolved(root).pathComponents
        let path = resolved(file).pathComponents
        guard path.count > base.count, path.starts(with: base) else { return nil }
        return path.dropFirst(base.count).joined(separator: "/")
    }

    static func safeURL(_ path: String, in root: URL) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { throw LocalFileError.invalidPath }
        let url = parts.reduce(root) { $0.appendingPathComponent(String($1)) }
        guard relativePath(url, in: root) != nil else { throw LocalFileError.invalidPath }
        return url
    }

    static func stableKey(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func siblingFiles(in parent: URL) -> [String: URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: parent, includingPropertiesForKeys: Array(fileKeys), options: [.skipsHiddenFiles])) ?? []
        return files.sorted { $0.lastPathComponent < $1.lastPathComponent }.reduce(into: [:]) { result, url in
            guard let values = try? url.resourceValues(forKeys: fileKeys), values.isSymbolicLink != true, values.isRegularFile == true else { return }
            let name = url.lastPathComponent.lowercased()
            if result[name] == nil { result[name] = url }
        }
    }

    static func cover(for url: URL, among files: [String: URL]) -> URL? {
        let stems = [url.deletingPathExtension().lastPathComponent.lowercased(), "cover", "folder", "front"]
        for stem in stems {
            for ext in ["jpg", "jpeg", "png", "heic", "webp"] {
                if let result = files[stem + "." + ext] { return result }
            }
        }
        return nil
    }

    static func signature(_ url: URL) -> String {
        let values = try? url.resourceValues(forKeys: fileKeys)
        return "\(url.lastPathComponent):\(values?.fileSize ?? -1):\(values?.contentModificationDate?.timeIntervalSince1970 ?? -1)"
    }
}
