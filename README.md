<div align="center">
  <img src="docs/assets/glider-logo.png" width="68" alt="">
  <h1>Glider</h1>
  <p><strong>Voice control for macOS, built in Swift.</strong><br>
  Open apps, arrange windows and steer tasks as they run.</p>
  <p>
    <a href="https://github.com/abdumannon-m/glider/releases/latest/download/Glider-macOS.dmg"><strong>Download for Mac</strong></a>
    &nbsp; · &nbsp; <a href="https://abdumannon-m.github.io/glider/">Website</a>
    &nbsp; · &nbsp; <a href="GUIDE.md">User guide</a>
    &nbsp; · &nbsp; <a href="https://github.com/abdumannon-m/glider/releases/tag/v1.2.0">Release notes</a>
  </p>
  <a href="https://abdumannon-m.github.io/glider/"><img src="docs/assets/glider-window.png" width="100%" alt="Illustrated command preview showing Glider arranging Safari and Notes side by side"></a>
</div>

## Get started

1. [Download the DMG](https://github.com/abdumannon-m/glider/releases/latest/download/Glider-macOS.dmg) for **Apple Silicon and macOS 14 or later**. Drag Glider into Applications.
2. Open Glider and choose the permissions you need. Start with **Local only** to try everyday commands without an API key.
3. Press **Control + Option + Space** and say “Open Notes,” or type in the floating panel. **Press Esc twice to stop.**

The community build is ad-hoc signed and has no Apple notarization. macOS may ask for confirmation on first launch. [ZIP and SHA-256 checksums](https://github.com/abdumannon-m/glider/releases/latest) · [Build from source](CONTRIBUTING.md#local-development-setup)

## What you can do

| Say or type | What Glider does |
| --- | --- |
| “Split screen with Safari and Notes” | Arranges the two apps side by side. |
| “Open the first result” | Finds a result on a supported page and opens it. |
| “Actually, open Calculator” | Changes course and drops pending steps from the earlier command. |
| “Wait for Save to appear then open Notes” | Checks for an enabled control before continuing. |
| “Play chess here as White” | Uses a vision model to play on an approved practice board in Smart + Drive. |

**New in 1.2** · Pause and resume eligible tasks, interrupt one task with another and inspect timings in the action timeline. Glider verifies supported outcomes, tries bounded recovery and stops when the result is unclear.

## Choose how Glider works

- **Drive** controls the mouse and keyboard. **Background** uses supported macOS Accessibility controls.
- **Dry-run** previews actions. **Guide** shows you where to click.
- **Smart** connects to your choice of OpenAI, Anthropic, Gemini, OpenRouter, Ollama, LM Studio or a compatible endpoint. Visual tasks send selected window images to the configured model. Remote requests may incur charges.

Glider can keep short text history in your Mac’s Keychain if you opt in. [Privacy and security](SECURITY.md) · [Model setup](GUIDE.md#use-any-ai-model-or-none-at-all) · [MCP integration](GUIDE.md#use-from-other-agents-mcp)

## Development

```sh
git clone https://github.com/abdumannon-m/glider.git
cd glider
swift test
bash scripts/build-app.sh
open build/Glider.app
```

[CI](https://github.com/abdumannon-m/glider/actions/workflows/ci.yml) runs the Swift tests, offline command replays and macOS build checks. The [benchmark report](BENCHMARKS.md) includes a full practice game against Sjeng, with a [replayable PGN](bench/match/2026-12-28.pgn).

[Contribute](CONTRIBUTING.md) · [Share feedback](https://abdumannon-m.github.io/glider/feedback.html) · [Report a bug](https://github.com/abdumannon-m/glider/issues/new?template=bug_report.yml) · [Changelog](CHANGELOG.md)

## Credits

Glider is [MIT licensed](LICENSE). Thanks to [Wingsuit](https://github.com/loperdev/wingsuit) and [Freefall](https://github.com/walidboulanouar/freefall) for ideas on search, execution modes and testing.
