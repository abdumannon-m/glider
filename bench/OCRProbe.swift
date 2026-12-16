import Foundation
import GliderCore
import ImageIO

@main
enum OCRProbe {
    struct Example: Decodable {
        let id: Int, image: String, say: String, tool: String
        let target: [Int], also_ok: [[Int]]
    }
    static func main() throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let examples = try JSONDecoder().decode(
            [Example].self, from: Data(contentsOf: dir.appendingPathComponent("tasks.json")))
        let count = max(1, Int(CommandLine.arguments.dropFirst(2).first ?? "3") ?? 3)
        print("mode,round,task,ms,outcome,tool,x,y")
        for rep in 0...count {
            for ex in examples {
                try autoreleasepool {
                    guard
                        let src = CGImageSourceCreateWithURL(
                            dir.appendingPathComponent(ex.image) as CFURL, nil),
                        let img = CGImageSourceCreateImageAtIndex(
                            src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
                    else { fatalError("Invalid fixture") }
                    let frame = Frame(
                        mapping: ScreenMapping(
                            displayX: 0, displayY: 0, displayWidth: Double(img.width),
                            displayHeight: Double(img.height), imageWidth: img.width, imageHeight: img.height),
                        image: img, display: 0)
                    let start = DispatchTime.now().uptimeNanoseconds
                    let request = Request(ex.say)
                    var tool = ""
                    var x = ""
                    var y = ""
                    var outcome = "defer"
                    if let request, request.role != .toggle, request.role != .field {
                        let items = try LocalVision.read(frame)
                        if let i = request.ocrIndex(items) {
                            let p = items[i].center
                            tool = request.verb == .point ? "point_at" : "click"
                            x = String(Int(p.x))
                            y = String(Int(p.y))
                            let match =
                                tool == ex.tool
                                && ([ex.target] + ex.also_ok).contains { b in
                                    b[0] <= Int(p.x) && Int(p.x) <= b[2] && b[1] <= Int(p.y) && Int(p.y) <= b[3]
                                }
                            outcome = match ? "hit" : "miss"
                        }
                    }
                    let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
                    print("accurate,\(rep),\(ex.id),\(ms),\(outcome),\(tool),\(x),\(y)")
                }
            }
        }
    }
}
