#if DEBUG
import AVFoundation
import Foundation

/// Synthetic audio for UI and upgrade tests. Release builds exclude it.
@MainActor
struct SimulatorMusicFixture {
    let localMusic: LocalMusicLibrary
    let defaults: UserDefaults
    let support: URL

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
            defaults.set(15.0, forKey: "appleMusicLyricsInterfaceAutoHideDelay")
            try? fm.removeItem(at: root)
            do {
                try fm.createDirectory(at: source, withIntermediateDirectories: true)
                try writeTone(to: source.appending(path: "Amber.flac"), frequency: 220)
                try writeTone(to: source.appending(path: "Blue.wav"), frequency: 297)
                let lyrics = """
                [00:00.00]First line
                [00:08.00]
                [00:12.00]Second line
                [00:24.00]Third line
                [00:30.00]
                """
                for name in ["Amber", "Blue"] {
                    try lyrics.write(
                        to: source.appending(path: "\(name).lrc"),
                        atomically: true,
                        encoding: .utf8
                    )
                }
            } catch { assertionFailure("Unable to create simulator fixture: \(error)") }
        }
        return Self(localMusic: LocalMusicLibrary(root: root.appending(path: "LocalMusic"), legacyRoot: source),
                    defaults: defaults, support: root.appending(path: "LegacySupport"))
    }

    private static func writeTone(to url: URL, frequency: Double) throws {
        let rate: Double = 44_100
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let settings: [String: Any] = url.pathExtension == "flac" ? [
            AVFormatIDKey: kAudioFormatFLAC,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitDepthHintKey: 16,
        ] : format.settings
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_410)!
        buffer.frameLength = buffer.frameCapacity
        for index in 0..<Int(buffer.frameLength) {
            let sample = Float(sin(2 * Double.pi * Double(index) * frequency / rate) * 0.015)
            buffer.floatChannelData?[0][index] = sample
            buffer.floatChannelData?[1][index] = sample
        }
        for _ in 0..<450 { try file.write(from: buffer) }
    }
}
#endif
