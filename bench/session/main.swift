import AppKit
import GliderCore

func probe() async throws {
  let endpoint = "http://127.0.0.1:" + CommandLine.arguments[1]
  let config = RouterConfig(apiKey: "local-placeholder", model: "sample", baseURL: endpoint)
  var context = AISession()
  let question = "What is our example?"
  let result = try await Router.answerQuestion(config, question: question, recentTurns: [])
  precondition(context.remember(question, result: result.answer, for: "sample"))
  let saved = try JSONEncoder().encode(context)
  var restored = try JSONDecoder().decode(AISession.self, from: saved)
  let followup = try await Router.answerQuestion(
    config, question: "What color?", recentTurns: restored.context(for: "sample"))
  precondition(followup.answer == "Blue")
  func frame(_ value: CGFloat) -> Frame {
    let ctx = CGContext(
      data: nil, width: 192, height: 108, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(gray: value, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 192, height: 108))
    return Frame(
      mapping: ScreenMapping(
        displayX: 0, displayY: 0, displayWidth: 192, displayHeight: 108, imageWidth: 192,
        imageHeight: 108), image: ctx.makeImage()!, display: 1)
  }
  let pt = CGPoint(x: 95, y: 52)
  var motion = ScreenMotion(frame(0).motionSample(at: pt))
  let image = frame(0.8)
  for expected in [ScreenMotion.State.moving, .moving, .settled] {
    precondition(motion.observe(image.motionSample(at: pt)) == expected)
  }
  let reply = try await Router.vision(
    config, command: "Describe this", frame: image, history: [],
    recentTurns: restored.context(for: "sample"))
  precondition(reply.text == "Image")
  let separate = try await Router.answerQuestion(
    config, question: "Another app", recentTurns: restored.context(for: "different"))
  precondition(separate.answer == "Empty")
}
try await probe()
