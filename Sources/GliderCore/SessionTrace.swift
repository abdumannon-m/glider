import Foundation

/// Redacts sensitive field values and API keys before writing session traces to disk.
public enum SessionRedactor {
    private static let sensitiveFieldWords: Set<String> = [
        "password", "passcode", "secret", "pin", "token", "credential", "cvv", "otp", "key",
    ]

    public static func sanitize(_ text: String) -> String {
        var out = text
        if out.range(of: #"sk-[A-Za-z0-9_-]{12,}"#, options: .regularExpression) != nil {
            out = out.replacingOccurrences(
                of: #"sk-[A-Za-z0-9_-]{12,}"#, with: "[REDACTED_KEY]", options: .regularExpression)
        }
        let lower = out.lowercased()
        let words = Set(Request.normalize(out).split(separator: " ").map(String.init))
        if !sensitiveFieldWords.isDisjoint(with: words),
            lower.contains(" field to ") || lower.hasPrefix("fill ") || lower.hasPrefix("enter ")
                || lower.contains("replace ")
        {
            return "[REDACTED_SENSITIVE_FIELD_COMMAND]"
        }
        return out
    }
}

/// Streaming mono/multi-channel 16-bit PCM RIFF/WAVE writer with finalized header sizes.
public final class PCM16WavWriter {
    public let url: URL
    public let sampleRate: Int
    public let channels: Int
    private var handle: FileHandle?
    private var dataBytes: UInt32 = 0
    private var closed = false

    public init(url: URL, sampleRate: Int, channels: Int = 1) throws {
        precondition(sampleRate > 0 && channels > 0)
        self.url = url
        self.sampleRate = sampleRate
        self.channels = channels
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let fh = try FileHandle(forWritingTo: url)
        try fh.write(contentsOf: Self.header(sampleRate: sampleRate, channels: channels, dataBytes: 0))
        self.handle = fh
    }

    public func append(pcm16 data: Data) {
        guard !closed, let handle, !data.isEmpty else { return }
        let remaining = Int(UInt32.max - 44) - Int(dataBytes)
        let count = min(data.count, max(0, remaining))
        guard count > 0 else { return }
        let slice = count == data.count ? data : data.prefix(count)
        try? handle.write(contentsOf: slice)
        dataBytes &+= UInt32(count)
    }

    public func append(floats: [Float]) {
        guard !closed, !floats.isEmpty else { return }
        var pcm = Data(capacity: floats.count * 2)
        for sample in floats {
            let clamped = max(-1.0, min(1.0, sample.isFinite ? sample : 0))
            let scaled = Int16((clamped * 32767.0).rounded())
            var le = scaled.littleEndian
            withUnsafeBytes(of: &le) { pcm.append(contentsOf: $0) }
        }
        append(pcm16: pcm)
    }

    @discardableResult
    public func finish() -> (durationSec: Double, dataBytes: Int) {
        if closed { return (durationSeconds, Int(dataBytes)) }
        closed = true
        if let handle {
            try? handle.seek(toOffset: 0)
            try? handle.write(contentsOf: Self.header(sampleRate: sampleRate, channels: channels, dataBytes: dataBytes))
            try? handle.close()
        }
        handle = nil
        return (durationSeconds, Int(dataBytes))
    }

    public var durationSeconds: Double {
        let bytesPerSec = Double(sampleRate * channels * 2)
        return bytesPerSec > 0 ? Double(dataBytes) / bytesPerSec : 0
    }

    deinit {
        if !closed { _ = finish() }
    }

    public static func header(sampleRate: Int, channels: Int, dataBytes: UInt32) -> Data {
        let bitsPerSample: UInt16 = 16
        let blockAlign = UInt16(channels) * (bitsPerSample / 8)
        let byteRate = UInt32(sampleRate) * UInt32(blockAlign)
        let chunkSize = UInt32(36) &+ dataBytes

        var data = Data(capacity: 44)
        func appendLE<T: FixedWidthInteger>(_ value: T) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46])  // "RIFF"
        appendLE(chunkSize)
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45])  // "WAVE"
        data.append(contentsOf: [0x66, 0x6D, 0x74, 0x20])  // "fmt "
        appendLE(UInt32(16))  // PCM subchunk size
        appendLE(UInt16(1))   // AudioFormat = PCM
        appendLE(UInt16(channels))
        appendLE(UInt32(sampleRate))
        appendLE(byteRate)
        appendLE(blockAlign)
        appendLE(bitsPerSample)
        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61])  // "data"
        appendLE(dataBytes)
        return data
    }
}

/// Fixed-size rolling ring buffer for PCM16 pre-roll audio (captures speech just before VAD triggers).
public struct PCMPreRollBuffer: Sendable {
    public let maxBytes: Int
    private var chunks: [Data] = []
    private var totalBytes = 0

    public init(maxBytes: Int) {
        self.maxBytes = max(0, maxBytes)
    }

    public mutating func append(_ chunk: Data) {
        guard maxBytes > 0, !chunk.isEmpty else { return }
        chunks.append(chunk)
        totalBytes += chunk.count
        while totalBytes > maxBytes, !chunks.isEmpty {
            let excess = totalBytes - maxBytes
            if chunks[0].count <= excess {
                totalBytes -= chunks[0].count
                chunks.removeFirst()
            } else {
                chunks[0] = Data(chunks[0].dropFirst(excess))
                totalBytes -= excess
            }
        }
    }

    public mutating func drain() -> Data {
        guard totalBytes > 0 else { return Data() }
        var out = Data(capacity: totalBytes)
        for c in chunks { out.append(c) }
        chunks.removeAll(keepingCapacity: true)
        totalBytes = 0
        return out
    }

    public mutating func clear() {
        chunks.removeAll(keepingCapacity: true)
        totalBytes = 0
    }
}

/// Encodes structured JSONL events without external dependencies.
public enum TraceJSON {
    public static func line(_ payload: [String: Any]) -> Data? {
        guard JSONSerialization.isValidJSONObject(payload),
            var data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        else { return nil }
        data.append(0x0A)
        return data
    }
}
