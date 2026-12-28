import Foundation

/// A local change detector, never evidence of semantic success.
public struct ScreenMotion: Sendable {
    public enum State: String, Sendable {
        case waiting = "Watching", moving = "In motion", loading = "Loading", settled = "Settled"
    }
    public struct Sample: Sendable {
        public static let width = 96, height = 54
        let pixels: [UInt8]
        let target: [UInt8]?
        public init(pixels: [UInt8], target: [UInt8]? = nil) {
            self.pixels = pixels
            self.target = target
        }

        /// Reject tiny isolated changes. A tile can change in brightness or edge contrast.
        func changedTiles(from other: Sample) -> Int {
            var hits = [Int](repeating: 0, count: 48)
            for i in pixels.indices {
                let x = i % Self.width, y = i / Self.width
                let d = Int(pixels[i]) - Int(other.pixels[i])
                let edge = x > 0 ? abs(d - (Int(pixels[i-1]) - Int(other.pixels[i-1]))) : 0
                if abs(d) >= 12 || edge >= 20 { hits[(y / 9) * 8 + x / 12] += 1 }
            }
            return hits.filter { $0 >= 5 }.count
        }
    }

    private let baseline: Sample
    private var previous: Sample
    private var quiet = 0
    public init(_ start: Sample) { baseline = start; previous = start }

    public mutating func observe(_ next: Sample, loading: Bool = false) -> State {
        guard baseline.pixels.count == Sample.width * Sample.height,
              next.pixels.count == baseline.pixels.count,
              next.target?.count == baseline.target?.count, next.target?.isEmpty != true else {
            quiet = 0
            return .waiting
        }
        defer { previous = next }
        if loading { quiet = 0; return .loading }
        let changed: Bool
        let moving: Bool
        if let patch = next.target, let original = baseline.target, let last = previous.target {
            // A movie or clock elsewhere should neither start nor stall a targeted click.
            changed = FrameGate.differs(original, patch, pixelThreshold: 12, fraction: 0.005)
            moving = FrameGate.differs(last, patch, pixelThreshold: 12, fraction: 0.005)
                || next.changedTiles(from: previous) >= 6
        } else {
            changed = next.changedTiles(from: baseline) > 0
            moving = next.changedTiles(from: previous) > 0
        }
        guard changed else { quiet = 0; return .waiting }
        quiet = moving ? 0 : quiet + 1
        return quiet >= 2 ? .settled : .moving
    }
}
