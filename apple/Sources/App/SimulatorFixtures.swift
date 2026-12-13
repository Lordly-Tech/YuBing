#if DEBUG
import Foundation

// A deterministic audio signal generated for the simulator tests. This file contributes no release code.
enum SimulatorFixtures {
    static func pathsIfRequested() -> LibraryPaths? {
        let flags = ProcessInfo.processInfo.arguments
        guard flags.contains("-yubing-ui-fixture") else { return nil }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("YuBingSimulatorFixture", isDirectory: true)
        let paths = LibraryPaths(library: root.appendingPathComponent("Library"), support: root.appendingPathComponent("Support"), artwork: root.appendingPathComponent("Artwork"))
        if flags.contains("-yubing-ui-fixture-reset") {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.createDirectory(at: paths.library, withIntermediateDirectories: true)
            try? tone().write(to: paths.library.appendingPathComponent("Amber.wav"))
            try? tone(frequency: 297).write(to: paths.library.appendingPathComponent("Blue.wav"))
            try? Data("[00:00.00]Amber first line\n[00:12.00]Amber second line\n[00:24.00]Amber third line".utf8)
                .write(to: paths.library.appendingPathComponent("Amber.lrc"))
        }
        return paths
    }

    static func tone(seconds: Int = 45, frequency: Double = 220) -> Data {
        let rate = 12_000
        let samples = rate * seconds
        let sampleBytes = UInt32(samples * 2)
        var output = Data("RIFF".utf8)
        output.appendLittleEndian(sampleBytes + 36)
        output.append(Data("WAVEfmt ".utf8))
        output.appendLittleEndian(UInt32(16))
        output.appendLittleEndian(UInt16(1))
        output.appendLittleEndian(UInt16(1))
        output.appendLittleEndian(UInt32(rate))
        output.appendLittleEndian(UInt32(rate * 2))
        output.appendLittleEndian(UInt16(2))
        output.appendLittleEndian(UInt16(16))
        output.append(Data("data".utf8))
        output.appendLittleEndian(sampleBytes)
        let signal: [Int16] = (0..<samples).map { sample in
            Int16((sin(2 * Double.pi * Double(sample) * frequency / Double(rate)) * 150).rounded()).littleEndian
        }
        signal.withUnsafeBytes { output.append(contentsOf: $0) }
        return output
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var value = value.littleEndian
        Swift.withUnsafeBytes(of: &value) { append(contentsOf: $0) }
    }
}
#endif
