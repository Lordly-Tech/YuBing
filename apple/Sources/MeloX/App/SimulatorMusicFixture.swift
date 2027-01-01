#if DEBUG
import AVFoundation
import Foundation
import UIKit

/// Synthetic audio for UI and upgrade tests. Release builds exclude it.
@MainActor
struct SimulatorMusicFixture {
    let localMusic: LocalMusicLibrary
    let defaults: UserDefaults
    let support: URL

    static func writeLyricFixture(to url: URL, seconds: Int, lyrics: String) throws {
        try writeTone(to: url, frequency: 220, seconds: seconds)
        try embedMetadata(in: url, lyrics: lyrics)
    }

    nonisolated static var simulatedService: NearbyMusicService? {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-yubing-ui-fixture"), args.contains("-yubing-ui-service") else { return nil }
        return NearbyMusicService.resolve(type: "_webdavs._tcp.", name: "Test Music", host: "fixture.invalid.", port: 443, txt: [:])
    }

    static func prepare() -> Self? {
        let flags = ProcessInfo.processInfo.arguments
        guard flags.contains("-yubing-ui-fixture") else { return nil }
        let fm = FileManager.default
        let root = URL.applicationSupportDirectory.appending(path: "YuBingSimulatorFixture")
        let source = root.appending(path: "LegacyMusic")
        let suite = "yu-bing.simulator.fixture"
        guard let defaults = UserDefaults(suiteName: suite) else { return nil }
        if flags.contains("-yubing-ui-fixture-reset") {
            defaults.removePersistentDomain(forName: suite)
            if flags.contains("-yubing-ui-dark") {
                defaults.set(AppAppearance.dark.rawValue, forKey: "appAppearance")
            }
            if flags.contains("-yubing-ui-inline-controls") {
                defaults.set(PlayerVolumeControlMode.independent.rawValue, forKey: "playerVolumeControlMode")
            }
            defaults.set(15.0, forKey: "appleMusicLyricsInterfaceAutoHideDelay")
            try? fm.removeItem(at: root)
            do {
                try fm.createDirectory(at: source, withIntermediateDirectories: true)
                // The first track must outlast cold player startup on slower CI simulators.
                let duration = flags.contains("-yubing-ui-long-track") ? 180 : 45
                try writeTone(to: source.appending(path: "Amber.flac"), frequency: 220, seconds: duration)
                try writeTone(to: source.appending(path: "Blue.wav"), frequency: 297)
                if flags.contains("-yubing-ui-inline-controls") {
                    try writeTone(to: source.appending(path: "Breeze.m4a"), frequency: 312, seconds: 8)
                    try writeTone(to: source.appending(path: "Cloud.wav"), frequency: 330, seconds: 8, pcm16: true)
                }
                let lyrics = """
                [00:00.00]First line
                [00:08.00]
                [00:12.00]Second line
                [00:24.00]Third line
                [00:30.00]
                """
                try embedMetadata(
                    in: source.appending(path: "Amber.flac"),
                    lyrics: lyrics,
                    album: "Fixture Album",
                    artist: "Fixture Artist"
                )
                if flags.contains("-yubing-ui-covers") {
                    for i in 1...12 {
                        let url = source.appending(path: "Cover \(i).flac")
                        try writeTone(to: url, frequency: Double(320 + i * 10))
                        try embedMetadata(in: url, lyrics: lyrics, album: "Record \(i)", artist: "Studio \(i)", hue: CGFloat(i) / 12)
                    }
                }
                try "Unsynchronized text".write(to: source.appending(path: "Amber.txt"), atomically: true, encoding: .utf8)
                try lyrics.write(to: source.appending(path: "Blue.lrc"), atomically: true, encoding: .utf8)
            } catch { assertionFailure("Unable to create simulator fixture: \(error)") }
        }
        return Self(localMusic: LocalMusicLibrary(root: root.appending(path: "LocalMusic"), legacyRoot: source,
                                                  proAccess: { flags.contains("-yubing-ui-covers") }),
                    defaults: defaults, support: root.appending(path: "LegacySupport"))
    }

    /// Exercise the embedded Vorbis comment and front cover path with generated media only.
    private static func embedMetadata(
        in url: URL,
        lyrics: String,
        album: String? = nil,
        artist: String? = nil,
        hue: CGFloat = 0.98
    ) throws {
        let source = try Data(contentsOf: url)
        guard source.starts(with: Data("fLaC".utf8)) else { throw CocoaError(.fileReadCorruptFile) }
        var bytes = Data(source.prefix(4))
        var index = 4
        while true {
            guard index + 4 <= source.count else { throw CocoaError(.fileReadCorruptFile) }
            let header = source[index]
            let length = source[(index + 1)..<(index + 4)].reduce(0) { $0 * 256 + Int($1) }
            let next = index + 4 + length
            guard next <= source.count else { throw CocoaError(.fileReadCorruptFile) }
            if header & 0x7f != 4 {
                bytes.append(header & 0x7f)
                bytes.append(source[(index + 1)..<next])
            }
            index = next
            if header & 0x80 != 0 { break }
        }
        func integer(_ value: Int, little: Bool = false) -> Data {
            let word = UInt32(value)
            return withUnsafeBytes(of: little ? word.littleEndian : word.bigEndian) { Data($0) }
        }
        let fields = [
            "LYRICS=\(lyrics)",
            album.map { "ALBUM=\($0)" },
            artist.map { "ARTIST=\($0)" },
        ].compactMap { $0 }
        var comments = integer(0, little: true)
        comments.append(integer(fields.count, little: true))
        for field in fields {
            let data = Data(field.utf8)
            comments.append(integer(data.count, little: true))
            comments.append(data)
        }
        bytes.append(4)
        bytes.append(integer(comments.count).suffix(3))
        bytes.append(comments)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let canvas = CGRect(x: 0, y: 0, width: 512, height: 512)
        let cover = UIGraphicsImageRenderer(bounds: canvas, format: format).jpegData(withCompressionQuality: 0.9) { ctx in
            UIColor(red: 0.16, green: 0.08, blue: 0.29, alpha: 1).setFill()
            ctx.fill(canvas)
            for step in 0..<16 {
                let t = CGFloat(step) / 15
                UIColor(hue: (hue + t * 0.15).truncatingRemainder(dividingBy: 1), saturation: 0.84, brightness: 0.6 + t * 0.4, alpha: 1).setFill()
                ctx.cgContext.fillEllipse(in: canvas.insetBy(dx: 16 + 10 * CGFloat(step), dy: 16 + 10 * CGFloat(step)).offsetBy(dx: 92 * t, dy: -92 * t))
            }
        }
        var picture = integer(3)
        let mime = Data("image/jpeg".utf8)
        picture.append(integer(mime.count))
        picture.append(mime)
        for value in [0, 512, 512, 24, 0, cover.count] { picture.append(integer(value)) }
        picture.append(cover)
        bytes.append(0x86)
        bytes.append(integer(picture.count).suffix(3))
        bytes.append(picture)
        bytes.append(source[index...])
        try bytes.write(to: url, options: .atomic)
    }

    private static func writeTone(to url: URL, frequency: Double, seconds: Int = 45, pcm16: Bool = false) throws {
        let rate: Double = 44_100
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let settings: [String: Any]
        switch url.pathExtension {
        case "flac":
            settings = [AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: rate,
                        AVNumberOfChannelsKey: 2, AVEncoderBitDepthHintKey: 16]
        case "m4a":
            settings = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate,
                        AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000]
        default:
            settings = pcm16 ? AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate,
                                             channels: 2, interleaved: true)!.settings : format.settings
        }
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_410)!
        buffer.frameLength = buffer.frameCapacity
        for index in 0..<Int(buffer.frameLength) {
            let sample = Float(sin(2 * Double.pi * Double(index) * frequency / rate) * 0.015)
            buffer.floatChannelData?[0][index] = sample
            buffer.floatChannelData?[1][index] = sample
        }
        for _ in 0..<(seconds * 10) { try file.write(from: buffer) }
    }
}
#endif
