<div align="center">
  <img src="Resources/GliderLogo.png" alt="Glider logo" width="104" height="104" />

  <h1>Glider</h1>

  <p><strong>The open-source, voice-first macOS assistant — an open-source alternative to Skydive.</strong></p>

  <p>
    Control your Mac with natural speech: launch apps, split windows, stream multi-step commands, read &amp; summarize pages, dictate across languages, and automate visual tasks — starting completely free and local on your Mac.
  </p>

  <p>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-3b82f6?style=flat-square" alt="MIT License" /></a>
    <a href="#quick-start"><img src="https://img.shields.io/badge/macOS-14%2B-111827?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" /></a>
    <a href="Package.swift"><img src="https://img.shields.io/badge/Swift-5.10%2B-f97316?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.10+" /></a>
    <a href="https://github.com/abdumannon-m/glider/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/abdumannon-m/glider/ci.yml?branch=main&style=flat-square&label=CI" alt="CI Status" /></a>
    <a href="https://abdumannon-m.github.io/glider/feedback.html"><img src="https://img.shields.io/badge/Feedback-Share%20Ideas-06b6d4?style=flat-square" alt="Share Feedback" /></a>
    <a href="CONTRIBUTING.md"><img src="https://img.shields.io/badge/PRs-Welcome-10b981?style=flat-square" alt="PRs Welcome" /></a>
  </p>

  <p>
    <a href="#quick-start">Quick Start</a> ·
    <a href="#features">Features</a> ·
    <a href="#voice-commands-to-try">Commands</a> ·
    <a href="#modes--safety">Modes &amp; Safety</a> ·
    <a href="#architecture">Architecture</a> ·
    <a href="https://abdumannon-m.github.io/glider/feedback.html"><strong>Feedback Page</strong></a> ·
    <a href="CONTRIBUTING.md">Contributing</a>
  </p>
</div>

---

## Why Glider?

Voice-first Mac assistants like **Skydive** show how fast desktop computing can feel when you can just speak your intent. **Glider** brings that same fluid experience to everyone as a **transparent, community-driven, MIT-licensed open-source project**:

- **Local-first & `$0` everyday control** — Opening apps, splitting windows, switching tabs, scrolling, media keys, and clicking visible controls via Accessibility & Vision OCR run locally on your Mac with no API key required.
- **Bring Your Own Key (BYOK)** — Add an optional OpenAI API key (stored strictly in your macOS Keychain) for multi-step visual tasks, multilingual speech transcription, and OpenAI Realtime Live Voice mode.
- **Transparent & privacy-respecting** — Zero telemetry, full source code visibility, explicit confirmation policies, and **opt-in** local debug logging (off by default).
- **Open to improvements** — Glider is built in the open. Whether you want to suggest an idea, report a bug, add a language, or submit a Pull Request, **we welcome contributions of all sizes**.

---

## Features

- **Floating Voice Island & Live Visual Feedback**: Click the floating Glider orb (or press `Control–Option–Space`) to start or stop talking. Hover to expand live status, voice bars, transcript, Finish, and Settings. A subtle traveling blue screen-edge beam and wing pointer show exactly where Glider acts — and pressing `Esc` twice stops everything instantly.
- **Real-Time Action Streaming & Always-Listening Queue**: Long multi-step commands (like *"Open Safari, open YouTube, and search for SpaceX"*) begin executing safe leading steps while you are still speaking, and follow-ups spoken while Glider is working queue automatically.
- **Persistent, Non-Intrusive Reply Card**: Answers to questions and page summaries stay pinned below Glider without stealing keyboard focus from the app you're working in, with scrollable text, one-click Copy, and explicit Dismiss (`×`).
- **Multilingual Voice, OCR & Inline Language Switching**: Supports on-device English and Russian, plus **Auto (All)** multilingual transcription (`gpt-4o-mini-transcribe`), automatic multilingual screen OCR, inline language switches while dictating, natural spoken replies (`gpt-4o-mini-tts`), and optional **“Hey Glider”** wake-word mode.
- **Verified Window Management**: Split two apps 50/50, swap sides, tile, maximize, or center windows — Glider verifies actual post-resize bounds rather than assuming a move succeeded.
- **Fast Local Intent Engine (`GliderCore`)**: Everyday commands resolve in under 20 ms locally with zero API cost, complete with mid-sentence self-corrections (*"Turn off Preview mode, no, Preview limits"*).

---

## Quick Start

### Requirements

- **macOS 14.0 (Sonoma)** or newer
- **Swift 5.10+ / Xcode Command Line Tools** (when building from source)
- **Optional:** An OpenAI API key for **Smart** AI fallback, **Auto** multilingual transcription, and **Live voice** mode

### Option 1: Build from Source (Recommended — 3 commands)

```sh
git clone https://github.com/abdumannon-m/glider.git
cd glider
bash scripts/build-app.sh
open build/Glider.app
```

> Want to run the unit test suite first? Run `swift test` — all core intent, planner, window, and safety tests execute in under a second.

### Option 2: Download from GitHub Releases

1. Download the latest `Glider-v*-macos.zip` from the [**Releases**](https://github.com/abdumannon-m/glider/releases) page.
2. Unzip and move `Glider.app` to `/Applications`.
3. Because community release builds are currently ad-hoc signed (not yet Apple-notarized), macOS Gatekeeper may ask you to confirm on first launch:
   - **Right-click `Glider.app` → Open → Open**, or run `xattr -cr /Applications/Glider.app` in Terminal.

### First-Run Permissions & Controls

| Permission | Used For |
| --- | --- |
| **Accessibility** | Clicking UI controls, reading labels, window splitting/resizing, and keyboard shortcuts |
| **Screen Recording** | Local Vision OCR and visual screen context for Smart / Live modes |
| **Microphone & Speech Recognition** | Voice command input and on-device dictation |

**Essential Controls:**
- **`Control–Option–Space`** (or click the floating orb) — Start / stop listening
- **Hover the orb** — Expand live transcript, voice level bars, Finish button, and Settings
- **Press `Esc` twice** — Emergency stop at any time
- **Menu bar icon** — Show/hide Glider, start/stop, open the Feedback page, or quit

---

## Voice Commands to Try

| Category | Example Commands |
| --- | --- |
| **Windows & Splits** | *"Split the screen with Safari and Notes"* · *"Half screen Telegram, half screen Claude"* · *"Раздели экран Телеграм и Клод"* · *"Swap sides"* |
| **Multi-Step Streaming** | *"Open Safari, open YouTube, and search for SpaceX"* (starts opening apps while you're still speaking) |
| **Media & YouTube** | *"Play music from A Star Is Born"* · *"Включи музыку из фильма A Star Is Born"* · *"Pause it"* · *"Turn up the volume"* · *"Mute"* · *"Next song"* |
| **Reading & Q&A** | *"Summarize this page"* · *"Who is the CEO of Apple?"* · *"What does this email say?"* |
| **Navigation & Search** | *"Switch to Telegram"* · *"Switch to tab Roadmap"* · *"Find in page pricing"* · *"Search Mail for invoices"* · *"Search files for roadmap"* |
| **Controls & Forms** | *"List controls"* · *"Click control 2"* · *"Enable preview mode then focus Project field"* · *"Fill fields Project = Spring \| Author = Ada"* |
| **Mid-Sentence Corrections** | *"Turn off Preview mode, no, Preview limits"* (last target wins) |

---

## Modes & Safety

### Operating Modes

| Mode | What It Uses | Network / API Key |
| --- | --- | --- |
| **Local only** | Apple on-device speech, Accessibility, Vision OCR, and `GliderCore` local routing | None (`$0`) — web shortcuts still open requested URLs |
| **Smart** *(default)* | Tries fast local routing first; falls back to OpenAI (ranked screen map of up to 48 elements, native `open_app`/`open_url`/`arrange_windows` tools, and visual fallback via `gpt-6-luna` with optional `gpt-6.1-terra` escalation) | Works free locally without a key; optional OpenAI BYOK |
| **Live voice** | End-to-end OpenAI Realtime API session with voice replies and on-demand screen context | Requires OpenAI key + Screen Recording |

### Confirmation Speeds

| Level | Behavior |
| --- | --- |
| **Fast** *(default)* | Snappy 460 ms pause detection; runs everyday actions hands-free while flagging recognized destructive, payment, and account actions for confirmation. |
| **Balanced** | Runs clicks and drafts right away; asks for confirmation before sending messages, posting, or deleting. |
| **Careful** | Requires approval and target verification before clicks, shortcuts, and opening links. |

When a review prompt appears, press `Esc` or click **Cancel** to decline; **Allow** / `Return` activates after a 1-second safety delay and times out after 30 seconds.

---

## Privacy & Local Session Logs

- **No telemetry or external analytics.** Glider never phones home.
- **API keys stay in macOS Keychain** (`app.glider.openai`) and are never written to files or logs.
- **Local session recording is off by default.** If you want to debug or benchmark voice sessions, toggle **Record local voice & session logs** in **Settings → Advanced**, or launch with `--record-session [folder]` / `GLIDER_RECORD_DIR`.
- When enabled, sessions are stored privately on your Mac in owner-only (`0700`) folders under `~/Library/Application Support/Glider/voice-sessions/` with sensitive key patterns redacted. Summarize local sessions anytime with `python3 bench/history.py` or `python3 bench/analyze_voice_session.py`.

See [SECURITY.md](SECURITY.md) for full security and privacy details.

---

## Architecture

```mermaid
flowchart LR
    Voice["Voice Input (Apple Speech / Whisper / Realtime)"] --> Core["GliderCore (Pure Swift)"]
    Core -->|"Fast Local (<20ms, $0)"| Exec["Executor (AX / CGEvent / Window Manager)"]
    Core -->|"Unresolved + Smart Mode"| Router["Smart Router (ScreenMap + Vision + OpenAI BYOK)"]
    Router --> Safety["Safety Policy & Review Gate"]
    Safety --> Exec
    Exec --> UI["Floating Island, Reply Card & Wing Overlay"]
```

- `Sources/GliderCore/` — Pure Swift logic with no AppKit dependency (intent parsing, streaming clauses, screen ranking, window commands, safety checks, pricing, redaction).
- `Sources/Glider/` — Native macOS app (SwiftUI floating island, border-beam overlay, Accessibility & Vision capture, speech dictation, executor, Smart & Live routers).
- `Sources/GliderFixture/` — Lightweight fixture window for automated pointer & window-layout verification.
- `Tests/GliderCoreTests/` — Fast unit test suite (`swift test`).
- `bench/` — Offline replay checks, synthetic screen grounding tasks, and speech benchmarks.
- `docs/` — GitHub Pages landing page & interactive Feedback page.

---

## We're Open to Improvements & Feedback!

Glider is built for the community — **your feedback, bug reports, ideas, and Pull Requests directly shape where this goes next.**

- 💬 **Dedicated Feedback Page (no GitHub account required):** [**abdumannon-m.github.io/glider/feedback.html**](https://abdumannon-m.github.io/glider/feedback.html)
- 📋 **In-repo Feedback Guide:** See [**FEEDBACK.md**](FEEDBACK.md)
- 🐛 **Issues & Feature Requests:** Open a [**Bug Report**](https://github.com/abdumannon-m/glider/issues/new?template=bug_report.yml), [**Feature Request**](https://github.com/abdumannon-m/glider/issues/new?template=feature_request.yml), or [**User Feedback Issue**](https://github.com/abdumannon-m/glider/issues/new?template=feedback.yml)
- 📧 **Direct Email:** [**abdumannonmurodiy@gmail.com**](mailto:abdumannonmurodiy@gmail.com?subject=Glider%20Feedback)
- 🛠️ **Open a Pull Request:** Got a fix, new command, or improvement? Fork the repo, open a PR, and we'll take it from there! Read [**CONTRIBUTING.md**](CONTRIBUTING.md) to get started.

### Ideas & Areas Where Help Is Especially Welcome

- **More model providers**: Anthropic Claude, Google Gemini, and local Ollama / MLX vision & speech backends
- **Distribution**: Homebrew Cask formula and Developer ID notarization
- **Multilingual expansion**: Additional local voice command grammars and app aliases
- **User-configurable custom voice shortcuts & macros**
- **Accessibility compatibility** across niche macOS & Electron apps

---

## Benchmarks & Developer Verification

```sh
swift test                                        # Pure Swift unit tests (<1s)
bash bench/replay_checks.sh                       # Offline replay checks
bash bench/layout_windows.sh                      # Live fixture window-split check
bash bench/speech/run.sh 3                        # On-device synthetic speech check
bash bench/panel/shots.sh /tmp/glider-panel       # Panel UI snapshot generator
```

---

## License

Glider is released under the [**MIT License**](LICENSE). Use it, fork it, improve it, and share it freely.
