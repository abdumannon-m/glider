// Parser-only benchmark. No app activation, input, screenshot or API request.
import Foundation
import GliderCore

let cases = [
    ("split the screen with Claude and Gemini", "Claude", "Antigravity"),
    ("I told you to split the screen on the left side Gemini on the right side Claude", "Antigravity", "Claude"),
    ("split screen with Telegram and Antigravity", "Telegram", "Antigravity"),
    ("split screen with Telegram Claude", "Telegram", "Claude"),
    ("split screen Telegram on left cloud on the right hand", "Telegram", "Claude")
]
for (i, command) in cases.enumerated() {
    let expected = NaturalIntent.windowLayout(.split(left: command.1, right: command.2))
    let actual = NaturalIntent(command.0)
    print("\(CommandLine.arguments[1]),\(i + 1),\(actual == expected ? 1 : 0)")
}
