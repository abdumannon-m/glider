import AppKit
import GliderCore

private struct PracticeBoard: Decodable {
    let status, squares, recent: String
    let highlights: [Int]
    let selected: Int?
    let finished: Bool

    func draw() -> Frame {
        let ctx = CGContext(
            data: nil, width: 800, height: 800, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        func label(
            _ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, piece: Bool = false,
            white: Bool = true
        ) {
            var attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: size, weight: .medium),
                .foregroundColor: white ? NSColor.white : NSColor.black,
            ]
            if piece && white {
                attrs[.strokeColor] = NSColor.black
                attrs[.strokeWidth] = -2.5
            }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attrs))
            let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            ctx.textPosition = CGPoint(x: x - box.midX, y: y - box.midY)
            CTLineDraw(line, ctx)
        }
        ctx.setFillColor(gray: 0.15, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 800))
        label(status, 400, 760, 29)
        label(recent, 400, 19, 19)
        let glyphs = Dictionary(uniqueKeysWithValues: zip("prnbqk", "♟♜♞♝♛♚"))
        for (i, p) in squares.enumerated() {
            let col = i % 8
            let row = i / 8
            let x = CGFloat(col + 1) * 80
            let y = CGFloat(8 - row) * 80
            if i == selected {
                ctx.setFillColor(red: 0.3, green: 0.7, blue: 1, alpha: 1)
            } else if highlights.contains(i) {
                ctx.setFillColor(red: 0.95, green: 0.8, blue: 0.35, alpha: 1)
            } else if (row + col).isMultiple(of: 2) {
                ctx.setFillColor(gray: 0.9, alpha: 1)
            } else {
                ctx.setFillColor(red: 0.45, green: 0.61, blue: 0.51, alpha: 1)
            }
            ctx.fill(CGRect(x: x, y: y, width: 80, height: 80))
            if let glyph = glyphs[Character(p.lowercased())] {
                label(String(glyph), x + 40, y + 40, 69, piece: true, white: p.isUppercase)
            }
            if col == 0 { label(String(8 - row), 53, y + 40, 23) }
            if row == 7 { label(String(Array("abcdefgh")[col]), x + 40, 59, 23) }
        }
        let mapping = ScreenMapping(
            displayX: 0, displayY: 0, displayWidth: 800, displayHeight: 800,
            imageWidth: 800, imageHeight: 800)
        return Frame(mapping: mapping, image: ctx.makeImage()!, display: 1)
    }
}

@MainActor private final class Match: VisualDriver {
    let config = RouterConfig(apiKey: KeyStore.load(for: .openai) ?? "")
    let referee = Process(), input = Pipe(), output = Pipe()
    var position: PracticeBoard!
    var current: Frame!

    func readBoard() throws {
        var bytes = Data()
        while true {
            let part = output.fileHandleForReading.availableData
            guard !part.isEmpty else { throw CaptureError.failed("Referee exited.") }
            bytes.append(part)
            if bytes.last == 10 { break }
        }
        position = try JSONDecoder().decode(PracticeBoard.self, from: bytes)
        current = position.draw()
        print(position.status, position.recent)
    }

    func play() async throws {
        guard config.isReady else { throw CaptureError.failed("Missing Glider OpenAI key.") }
        print("Model", config.effectiveDetailModel)
        referee.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])
        referee.arguments = [CommandLine.arguments[2], config.effectiveDetailModel]
        referee.standardInput = input
        referee.standardOutput = output
        try referee.run()
        defer { input.fileHandleForWriting.closeFile() }
        try readBoard()
        let state = VisualCheckpoint(
            goal: VisualGoal("Play chess here as White against the computer until game over")!,
            scope: "practice", mapping: current.mapping)
        let run = VisualRun(state: state, driver: self)
        defer {
            print(
                "Requests", run.state.progress.requests, "confirmed", run.state.progress.accepted,
                "estimated USD", run.state.dollars ?? -1)
        }
        let result = try await run.run()
        guard position.finished else { throw CaptureError.failed("Premature completion.") }
        print("Finished", result)
    }

    func validate() throws {}
    func capture(fresh: Bool) async throws -> Frame { current }
    func lock(_ surface: VisualSurface, frame: Frame) async throws {
        print("Locked", surface.corners)
    }
    func authorize(_ gesture: SurfaceGesture, summary: String) async throws {}
    func publish(_ state: VisualCheckpoint, label: String) {
        if label.hasPrefix("Waiting") { print(label) }
    }
    func confirmed() {}

    func decide(_ state: VisualCheckpoint, frame: Frame) async throws -> ModelReply {
        guard let cost = state.dollars, cost < 1 else { throw VisualProblem.exhausted }
        let n = state.progress.requests
        try frame.jpeg(quality: 0.9)?.write(to: URL(fileURLWithPath: "frame-\(n).jpg"))
        let start = Date()
        let reply = try await Router.inspectSurface(config, state, frame)
        print(
            n, String(format: "%.1fs", -start.timeIntervalSinceNow), state.changedCells,
            reply.text.prefix(550))
        return reply
    }

    func execute(_ gesture: SurfaceGesture) async throws {
        guard !position.finished else { throw VisualProblem.invalid }
        let cells = try [gesture.start, gesture.end].compactMap { $0 }.map { point -> Int in
            guard CGRect(x: 80, y: 80, width: 640, height: 640).contains(point) else {
                throw VisualProblem.moved
            }
            return (Int(point.y) / 80 - 1) * 8 + Int(point.x) / 80 - 1
        }
        try input.fileHandleForWriting.write(contentsOf: JSONEncoder().encode(cells) + Data([10]))
        try readBoard()
    }
}

setbuf(stdout, nil)
do { try await Match().play() } catch {
    print("Stopped", error.localizedDescription.prefix(180))
    exit(1)
}
