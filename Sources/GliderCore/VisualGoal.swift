import Foundation

/// Explicit requests for sustained screen work. Ordinary media playback and questions stay on their own routes.
public struct VisualGoal: Equatable, Sendable {
    public let instruction: String
    public let onScreen: Bool
    public let chess: Bool

    public init?(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!?")))
        if text.lowercased().hasPrefix("please ") { text.removeFirst(7) }
        let lower = text.lowercased()
        let prefixes = [
            "visual task ", "visual task: ", "watch and act ", "play this game", "play this board game",
            "play chess", "play a game of chess", "play a chess game", "play this chess game",
            "open chess and play", "drag ",
        ]
        guard
            let lead = prefixes.first(where: { lower == $0 || lower.hasPrefix($0.hasSuffix(" ") ? $0 : $0 + " ") }
            ),
            !lower.hasPrefix("play chess video"), !lower.hasPrefix("play chess music"),
            !lower.contains("on youtube"), !lower.contains("on spotify"),
            lead != "drag " || lower.contains(" to ")
        else { return nil }
        if lead.hasSuffix(" ") && lead != "drag " { text.removeFirst(lead.count) }
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        instruction = text
        chess = lead.contains("chess")
        onScreen =
            !chess || lower.contains("here") || lower.contains("this") || lower.contains("on screen")
            || lower.contains("chess.com") || lower.contains("lichess") || lower.contains("browser")
    }
}

public enum VisualProblem: LocalizedError, Equatable {
    case invalid, uncertain, repeated, exhausted, stagnant, moved
    public var errorDescription: String? {
        switch self {
        case .invalid: return "The model couldn’t identify a safe surface or action."
        case .uncertain: return "The last input couldn’t be confirmed. Check the surface before continuing."
        case .repeated: return "The model repeated an input or proposed too many failed changes."
        case .exhausted: return "Visual task limit reached. Check the current state."
        case .stagnant: return "No stable change appeared within the observation window."
        case .moved: return "The surface changed before input. No further action taken."
        }
    }
}

/// Coordinates are relative to the captured window. The model supplies the four outer corners clockwise.
/// Projection through a homography keeps cell centers aligned on tilted grids.
public struct VisualSurface: Codable, Sendable, Equatable {
    public let corners: [Int]
    public let columns: Int
    public let rows: Int

    public init(corners: [Int], columns: Int, rows: Int) throws {
        guard corners.count == 8, corners.allSatisfy({ (0...1000).contains($0) }),
            (columns == 0 && rows == 0) || ((1...64).contains(columns) && (1...64).contains(rows))
        else { throw VisualProblem.invalid }
        self.corners = corners
        self.columns = columns
        self.rows = rows
        let p = vertices
        for i in 0..<4 {
            let a = p[i]
            let b = p[(i + 1) % 4]
            let c = p[(i + 2) % 4]
            let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
            guard cross > 1500 else { throw VisualProblem.invalid }
        }
        guard p[0].x < p[1].x, p[3].x < p[2].x, p[0].y < p[3].y, p[1].y < p[2].y else {
            throw VisualProblem.invalid
        }
    }

    private var vertices: [CGPoint] {
        stride(from: 0, to: 8, by: 2).map { CGPoint(x: corners[$0], y: corners[$0 + 1]) }
    }

    public func bounds(in window: CGRect) -> CGRect {
        let xs = vertices.map(\.x)
        let ys = vertices.map(\.y)
        let x = xs.min()!
        let y = ys.min()!
        return CGRect(
            x: window.minX + x * window.width / 1000, y: window.minY + y * window.height / 1000,
            width: (xs.max()! - x) * window.width / 1000, height: (ys.max()! - y) * window.height / 1000)
    }

    public func point(_ address: [Int], in window: CGRect) throws -> CGPoint {
        guard address.count == 2 else { throw VisualProblem.invalid }
        let x = address[0]
        let y = address[1]
        let u: CGFloat
        let v: CGFloat
        if columns > 0 {
            guard (1...columns).contains(x), (1...rows).contains(y) else { throw VisualProblem.invalid }
            u = (CGFloat(x) - 0.5) / CGFloat(columns)
            v = (CGFloat(y) - 0.5) / CGFloat(rows)
        } else {
            guard (1..<1000).contains(x), (1..<1000).contains(y) else { throw VisualProblem.invalid }
            u = CGFloat(x) / 1000
            v = CGFloat(y) / 1000
        }
        let p = vertices
        let a = p[0]
        let b = p[1]
        let c = p[2]
        let d = p[3]
        let dx = a.x - b.x + c.x - d.x
        let dy = a.y - b.y + c.y - d.y
        let det = (b.x - c.x) * (d.y - c.y) - (d.x - c.x) * (b.y - c.y)
        let g = (dx * (d.y - c.y) - (d.x - c.x) * dy) / det
        let h = ((b.x - c.x) * dy - dx * (b.y - c.y)) / det
        func project(_ a: CGFloat, _ b: CGFloat, _ d: CGFloat) -> CGFloat {
            (a + (b - a + g * b) * u + (d - a + h * d) * v) / (1 + g * u + h * v) / 1000
        }
        let target = CGPoint(
            x: window.minX + window.width * project(a.x, b.x, d.x),
            y: window.minY + window.height * project(a.y, b.y, d.y))
        guard window.insetBy(dx: 1, dy: 1).contains(target) else { throw VisualProblem.invalid }
        return target
    }
}

/// Translate visible board labels into grid addresses without evaluating moves.
public enum BoardBottom: String, Decodable, Sendable {
    case white, black

    public func address(_ square: String) throws -> [Int] {
        let bytes = Array(square.utf8)
        guard bytes.count == 2, (97...104).contains(bytes[0]), (49...56).contains(bytes[1]) else {
            throw VisualProblem.invalid
        }
        let file = Int(bytes[0]) - 96
        let rank = Int(bytes[1]) - 48
        return self == .white ? [file, 9 - rank] : [9 - file, rank]
    }
}

public struct VisualDecision: Decodable, Sendable {
    public enum Kind: String, Decodable, Sendable { case locate, click, drag, wait, done, stop }
    public enum Effect: String, Decodable, Sendable { case none, applied, rejected, unknown }
    public let action: Kind
    public let effect: Effect
    public let summary: String
    public let from: [Int]?
    public let to: [Int]?
    public let bottom: BoardBottom?
    public let source: String?
    public let destination: String?
    public let surface: VisualSurface?
    public let risky: Bool?

    public static func parse(_ text: String) throws -> Self {
        var raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("```"), raw.hasSuffix("```"), let split = raw.firstIndex(of: "\n") {
            raw = String(raw[raw.index(after: split)...].dropLast(3))
        }
        guard raw.utf8.count < 8192, let result = try? JSONDecoder().decode(Self.self, from: Data(raw.utf8)),
            !result.summary.isEmpty, result.summary.count <= 300
        else { throw VisualProblem.invalid }
        return result
    }
}

extension VisualSurface {
    public init(from decoder: Decoder) throws {
        let keys = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            corners: keys.decode([Int].self, forKey: .corners),
            columns: keys.decode(Int.self, forKey: .columns), rows: keys.decode(Int.self, forKey: .rows))
    }
}

extension VisualSurface {
    /// Compare the centers of cells in two equally sized grayscale close-ups. No piece names or game rules.
    public func changedCells(previous: [UInt8], current: [UInt8], width: Int, height: Int) -> [[Int]] {
        guard columns > 0, columns <= 24, rows <= 24, (1...2048).contains(width), (1...2048).contains(height),
            current.count == width * height, previous.count == current.count
        else { return [] }
        let space = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        let box = bounds(in: space)
        let dx = max(1, width / (columns * 3))
        let dy = max(1, height / (rows * 3))
        var changes = [[Int]]()
        for row in 1...rows {
            for col in 1...columns {
                guard let center = try? point([col, row], in: space) else { continue }
                let x = Int((center.x - box.minX) * CGFloat(width) / box.width)
                let y = Int((center.y - box.minY) * CGFloat(height) / box.height)
                var count = 0
                var total = 0
                for j in max(0, y - dy)...min(height - 1, y + dy) {
                    for i in max(0, x - dx)...min(width - 1, x + dx) {
                        let index = j * width + i
                        total += 1
                        if abs(Int(current[index]) - Int(previous[index])) > 16 { count += 1 }
                    }
                }
                if total > 0 && count * 12 >= total { changes.append([col, row]) }
            }
        }
        return changes
    }
}
