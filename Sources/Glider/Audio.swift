import AVFoundation
import CoreAudio

/// Microphone in and voice out, both as 24 kHz mono 16-bit audio (what the Realtime API uses).
/// Echo cancellation is on, so Glider's own voice from the speakers does not count as the person talking.
final class VoiceIO {
    struct InputDeviceStatus {
        let name: String
        let muted: Bool
        let volume: Float?
        var isEffectivelySilent: Bool { muted || (volume ?? 1.0) <= 0.001 }
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let wire = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: true)!
    private let playFormat = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)!
    private var converter: AVAudioConverter?
    private var monoFormat: AVAudioFormat?
    private var running = false
    var onMicChunk: ((Data) -> Void)?
    var onMicLevel: ((Float) -> Void)?

    static var micPermission: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }
    static func requestMic() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }

    static func defaultInputStatus() -> InputDeviceStatus? {
        var devAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var devID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &devAddr, 0, nil, &size, &devID
        ) == noErr, devID != kAudioObjectUnknown else { return nil }

        var nameRef: Unmanaged<CFString>?
        var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var nameAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let name: String =
            AudioObjectGetPropertyData(devID, &nameAddr, 0, nil, &nameSize, &nameRef) == noErr
            ? (nameRef?.takeRetainedValue() as String? ?? "Microphone") : "Microphone"

        var muted = false
        for elem: UInt32 in [kAudioObjectPropertyElementMain, 1] {
            var muteAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: elem)
            var val: UInt32 = 0
            var mSize = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(devID, &muteAddr, 0, nil, &mSize, &val) == noErr {
                if val != 0 { muted = true }
                break
            }
        }

        var volume: Float?
        for elem: UInt32 in [kAudioObjectPropertyElementMain, 1] {
            var volAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: elem)
            var val: Float32 = 0
            var vSize = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(devID, &volAddr, 0, nil, &vSize, &val) == noErr {
                volume = val
                break
            }
        }
        return InputDeviceStatus(name: name, muted: muted, volume: volume)
    }

    @discardableResult
    static func unmuteDefaultInput() -> Bool {
        var devAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var devID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &devAddr, 0, nil, &size, &devID
        ) == noErr, devID != kAudioObjectUnknown else { return false }

        var ok = false
        for elem: UInt32 in [kAudioObjectPropertyElementMain, 1] {
            var muteAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: elem)
            var settable: DarwinBoolean = false
            if AudioObjectIsPropertySettable(devID, &muteAddr, &settable) == noErr, settable.boolValue {
                var zero: UInt32 = 0
                if AudioObjectSetPropertyData(
                    devID, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &zero
                ) == noErr {
                    ok = true
                }
            }
        }
        for elem: UInt32 in [kAudioObjectPropertyElementMain, 1] {
            var volAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: elem)
            var cur: Float32 = 1.0
            var vSize = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(devID, &volAddr, 0, nil, &vSize, &cur) == noErr, cur <= 0.05 {
                var settable: DarwinBoolean = false
                if AudioObjectIsPropertySettable(devID, &volAddr, &settable) == noErr, settable.boolValue {
                    var level: Float32 = 0.75
                    if AudioObjectSetPropertyData(
                        devID, &volAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &level
                    ) == noErr {
                        ok = true
                    }
                }
            }
        }
        return ok
    }

    func start(listen: Bool) throws {
        guard !running else { return }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: playFormat)
        if listen {
            let input = engine.inputNode
            try? input.setVoiceProcessingEnabled(true)
            let inFormat = input.outputFormat(forBus: 0)
            guard inFormat.sampleRate > 0, inFormat.channelCount > 0 else {
                engine.detach(player)
                throw CaptureError.failed("No microphone input available.")
            }
            let mono = AVAudioFormat(standardFormatWithSampleRate: inFormat.sampleRate, channels: 1)!
            guard let conv = AVAudioConverter(from: mono, to: wire) else {
                engine.detach(player)
                throw CaptureError.failed("Could not initialize microphone audio converter.")
            }
            monoFormat = mono
            converter = conv
            input.installTap(onBus: 0, bufferSize: 2400, format: inFormat) { [weak self] buffer, _ in
                self?.convertAndSend(buffer)
            }
        }
        engine.prepare()
        try engine.start()
        player.play()
        running = true
    }

    func stop() {
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        player.stop()
        engine.stop()
        engine.detach(player)
        converter = nil
        monoFormat = nil
        running = false
    }

    /// Queue a chunk of the model's voice for playback.
    func play(pcm16 data: Data) {
        guard running else { return }
        let frames = data.count / 2
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(frames)) else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        data.withUnsafeBytes { raw in
            let src = raw.bindMemory(to: Int16.self)
            let dst = buffer.floatChannelData![0]
            for i in 0..<frames { dst[i] = Float(Int16(littleEndian: src[i])) / 32768 }
        }
        player.scheduleBuffer(buffer)
    }

    /// The person started talking: cut Glider off mid-sentence.
    func interrupt() {
        guard running else { return }
        player.stop()
        player.play()
    }

    private func convertAndSend(_ buffer: AVAudioPCMBuffer) {
        guard let converter, let monoFormat, buffer.frameLength > 0, let channels = buffer.floatChannelData else {
            return
        }
        let frames = Int(buffer.frameLength)
        let chCount = Int(buffer.format.channelCount)
        guard let mono = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: buffer.frameLength),
            let dst = mono.floatChannelData?[0]
        else { return }
        mono.frameLength = buffer.frameLength
        var energy: Float = 0
        if chCount == 1 {
            let src = channels[0]
            for i in 0..<frames {
                let x = src[i]
                dst[i] = x
                energy += x * x
            }
        } else {
            let inv = 1.0 / Float(chCount)
            for i in 0..<frames {
                var sum: Float = 0
                for c in 0..<chCount { sum += channels[c][i] }
                let x = sum * inv
                dst[i] = x
                energy += x * x
            }
        }
        let rms = sqrt(energy / Float(max(1, frames)))
        onMicLevel?(min(1.0, rms * 8.0))

        let ratio = wire.sampleRate / monoFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: wire, frameCapacity: capacity) else { return }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return mono
        }
        guard error == nil, out.frameLength > 0, let ch = out.int16ChannelData else { return }
        onMicChunk?(Data(bytes: ch[0], count: Int(out.frameLength) * 2))
    }
}
