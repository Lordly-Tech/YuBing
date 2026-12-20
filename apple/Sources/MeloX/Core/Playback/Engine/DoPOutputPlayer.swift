#if os(iOS)
@preconcurrency import AVFoundation
import AudioToolbox
import Foundation
@preconcurrency import SFBAudioEngine
import YBAudio

enum DoPOutputError: LocalizedError {
    case requiresUSB
    case unsupportedDSD
    case unsupportedOutput
    case decoder(Error?)
    case output(Error?)

    var errorDescription: String? {
        switch self {
        case .requiresUSB:
            "DoP 直通需要连接支持的 USB DAC。"
        case .unsupportedDSD:
            "此 DSD 文件不是受支持的双声道 DSD64、DSD128 或 DSD256。"
        case .unsupportedOutput:
            "USB DAC 未接受 DoP 所需的采样率和 24 位输出格式。"
        case .decoder(let error), .output(let error):
            error?.localizedDescription ?? "DoP 播放失败。"
        }
    }
}

@MainActor
final class DoPOutputPlayer {
    var onStateChanged: (() -> Void)?
    var onEnded: (() -> Void)?
    var onFailure: ((Error) -> Void)?

    private(set) var isPlaying = false
    private(set) var isReady = false
    private(set) var position: TimeInterval = 0
    private(set) var duration: TimeInterval = 0

    private var outputUnit: AudioUnit?
    private var ring: OpaquePointer?
    private var decoder: DoPDecoder?
    private var decodeTask: Task<Void, Never>?
    private var clockTask: Task<Void, Never>?
    private var sourceURL: URL?
    private var outputSampleRate: Double = 0
    private var startingPosition: TimeInterval = 0
    private var generation = 0

    func load(url: URL, startAt: TimeInterval, autoplay: Bool) async throws {
        generation += 1
        let currentGeneration = generation
        await stopResources()
        guard currentGeneration == generation else { return }
        sourceURL = url

        guard AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: {
            $0.portType == .usbAudio
        }) else {
            throw DoPOutputError.requiresUSB
        }

        let decoder: DoPDecoder
        do {
            decoder = try DoPDecoder(url: url)
            try decoder.open()
        } catch {
            throw DoPOutputError.decoder(error)
        }

        let decodedFormat = decoder.processingFormat
        let rate = decodedFormat.sampleRate
        guard decodedFormat.channelCount == 2,
              [176_400.0, 352_800.0, 705_600.0, 384_000.0, 768_000.0].contains(rate),
              decodedFormat.streamDescription.pointee.mBitsPerChannel == 24 else {
            try? decoder.close()
            throw DoPOutputError.unsupportedDSD
        }

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setPreferredSampleRate(rate)
            try session.setActive(true)
        } catch {
            try? decoder.close()
            throw DoPOutputError.output(error)
        }
        guard abs(session.sampleRate - rate) < 1,
              session.currentRoute.outputs.contains(where: { $0.portType == .usbAudio }) else {
            try? decoder.close()
            throw DoPOutputError.unsupportedOutput
        }

        let dsdLength = decoder.length
        let target = max(startAt, 0)
        if target > 0 {
            do {
                try decoder.seek(to: AVAudioFramePosition(target * rate))
            } catch {
                try? decoder.close()
                throw DoPOutputError.decoder(error)
            }
        }
        guard currentGeneration == generation else {
            try? decoder.close()
            return
        }

        guard let ring = yb_dop_ring_create(3_145_728) else {
            try? decoder.close()
            throw DoPOutputError.output(nil)
        }
        self.ring = ring
        self.decoder = decoder
        outputSampleRate = rate
        startingPosition = target
        position = target
        duration = dsdLength > 0 ? Double(dsdLength) / rate : 0

        do {
            outputUnit = try Self.makeOutputUnit(sampleRate: rate, ring: ring)
        } catch {
            await clear()
            throw DoPOutputError.output(error)
        }

        decodeTask = Task.detached(priority: .userInitiated) { [weak self] in
            let error = Self.decode(decoder, into: ring)
            await self?.decoderFinished(error, generation: currentGeneration)
        }

        for _ in 0..<200 {
            guard currentGeneration == generation else { return }
            if yb_dop_ring_available(ring) >= 65_536 || yb_dop_ring_is_eof(ring) != 0 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard currentGeneration == generation else { return }
        guard yb_dop_ring_available(ring) > 0 else {
            await clear()
            throw DoPOutputError.decoder(nil)
        }

        isReady = true
        if autoplay {
            try startOutput()
        }
        onStateChanged?()
    }

    func play() throws {
        guard isReady, !isPlaying else { return }
        try startOutput()
        onStateChanged?()
    }

    func pause() {
        guard isPlaying else { return }
        if let outputUnit { AudioOutputUnitStop(outputUnit) }
        isPlaying = false
        onStateChanged?()
    }

    func seek(to time: TimeInterval, autoplay: Bool) async throws {
        guard let sourceURL else { return }
        try await load(url: sourceURL, startAt: time, autoplay: autoplay)
    }

    private func startOutput() throws {
        guard let outputUnit else { throw DoPOutputError.unsupportedOutput }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            throw DoPOutputError.output(error)
        }
        guard AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: {
            $0.portType == .usbAudio
        }), abs(AVAudioSession.sharedInstance().sampleRate - outputSampleRate) < 1 else {
            throw DoPOutputError.unsupportedOutput
        }
        let status = AudioOutputUnitStart(outputUnit)
        guard status == noErr else {
            throw DoPOutputError.output(NSError(domain: NSOSStatusErrorDomain, code: Int(status)))
        }
        isPlaying = true
        if clockTask == nil {
            clockTask = Task { @MainActor [weak self] in
                while let self, !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(100)) }
                    catch { return }
                    self.updateClock()
                }
            }
        }
    }

    private func updateClock() {
        guard let ring else { return }
        let frames = Double(yb_dop_ring_rendered_frames(ring))
        position = min(startingPosition + frames / outputSampleRate,
                       duration > 0 ? duration : .greatestFiniteMagnitude)
        if yb_dop_ring_is_eof(ring) != 0, yb_dop_ring_available(ring) == 0 {
            if isPlaying, let outputUnit { AudioOutputUnitStop(outputUnit) }
            isPlaying = false
            isReady = false
            clockTask?.cancel()
            clockTask = nil
            onStateChanged?()
            onEnded?()
        }
    }

    private func decoderFinished(_ error: Error?, generation: Int) {
        guard generation == self.generation else { return }
        if let error { onFailure?(DoPOutputError.decoder(error)) }
        else { onStateChanged?() }
    }

    nonisolated private static func decode(_ decoder: DoPDecoder, into ring: OpaquePointer) -> Error? {
        let format = decoder.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8_192) else {
            yb_dop_ring_set_eof(ring)
            return DoPOutputError.decoder(nil)
        }
        let channelBuffers = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        guard channelBuffers.count == 2,
              let left = channelBuffers[0].mData?.assumingMemoryBound(to: UInt8.self),
              let right = channelBuffers[1].mData?.assumingMemoryBound(to: UInt8.self) else {
            yb_dop_ring_set_eof(ring)
            return DoPOutputError.unsupportedDSD
        }

        let payload = UnsafeMutablePointer<UInt8>.allocate(capacity: 8_192 * 4)
        var decodeFailure: Error?
        defer {
            payload.deallocate()
            try? decoder.close()
        }

        while !Task.isCancelled {
            do {
                try decoder.decode(into: buffer, length: 8_192)
            } catch {
                decodeFailure = error
                break
            }
            let frames = Int(buffer.frameLength)
            if frames == 0 { break }
            for frame in 0..<frames {
                let sample = frame * 3
                let target = frame * 4
                // SFBAudioEngine emits DoP marker, then two bit-reversed DSD bytes.
                payload[target] = left[sample + 1]
                payload[target + 1] = left[sample + 2]
                payload[target + 2] = right[sample + 1]
                payload[target + 3] = right[sample + 2]
            }
            var written = 0
            let count = frames * 4
            while written < count && !Task.isCancelled {
                let amount = yb_dop_ring_write(ring, payload.advanced(by: written), count - written)
                if amount == 0 {
                    Thread.sleep(forTimeInterval: 0.003)
                } else {
                    written += amount
                }
            }
        }
        yb_dop_ring_set_eof(ring)
        return decodeFailure
    }

    private static func makeOutputUnit(sampleRate: Double, ring: OpaquePointer) throws -> AudioUnit {
        var description = AudioComponentDescription(
            componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_RemoteIO,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        guard let component = AudioComponentFindNext(nil, &description) else {
            throw DoPOutputError.unsupportedOutput
        }
        var unit: AudioUnit?
        var status = AudioComponentInstanceNew(component, &unit)
        guard status == noErr, let unit else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }

        var format = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked | kAudioFormatFlagIsBigEndian,
            mBytesPerPacket: 6,
            mFramesPerPacket: 1,
            mBytesPerFrame: 6,
            mChannelsPerFrame: 2,
            mBitsPerChannel: 24,
            mReserved: 0
        )
        status = AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat,
                                      kAudioUnitScope_Input, 0, &format,
                                      UInt32(MemoryLayout<AudioStreamBasicDescription>.size))
        guard status == noErr else {
            AudioComponentInstanceDispose(unit)
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }

        var callback = AURenderCallbackStruct(
            inputProc: { refCon, flags, timestamp, busNumber, frameCount, buffers in
                yb_dop_render_callback(
                    refCon,
                    flags,
                    timestamp,
                    busNumber,
                    frameCount,
                    buffers
                )
            },
            inputProcRefCon: UnsafeMutableRawPointer(ring)
        )
        status = AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback,
                                      kAudioUnitScope_Input, 0, &callback,
                                      UInt32(MemoryLayout<AURenderCallbackStruct>.size))
        guard status == noErr else {
            AudioComponentInstanceDispose(unit)
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        status = AudioUnitInitialize(unit)
        guard status == noErr else {
            AudioComponentInstanceDispose(unit)
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        return unit
    }

    func clear() async {
        generation += 1
        await stopResources()
    }

    private func stopResources() async {
        clockTask?.cancel()
        clockTask = nil
        isPlaying = false
        isReady = false
        let oldOutputUnit = outputUnit
        let oldDecodeTask = decodeTask
        let oldDecoder = decoder
        let oldRing = ring
        outputUnit = nil
        decodeTask = nil
        decoder = nil
        ring = nil
        sourceURL = nil
        position = 0
        duration = 0

        if let oldOutputUnit {
            AudioOutputUnitStop(oldOutputUnit)
            AudioUnitUninitialize(oldOutputUnit)
            AudioComponentInstanceDispose(oldOutputUnit)
        }
        oldDecodeTask?.cancel()
        if let oldDecodeTask { await oldDecodeTask.value }
        if let oldDecoder, oldDecoder.isOpen { try? oldDecoder.close() }
        if let oldRing { yb_dop_ring_destroy(oldRing) }
    }
}
#endif
