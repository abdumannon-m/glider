<div align="center">
  <img src="Resources/GliderLogo.png" alt="Glider logo" width="96" height="96" />

  <h1>Glider</h1>

  <p><strong>The pure-Swift, open-source voice-first macOS assistant — an ultra-light alternative to Skydive &amp; Freefall.</strong></p>

  <p>
    Talk (or type), and your Mac glides. <strong>2.4 MB native macOS DMG</strong> · zero Python · works on Apple Silicon &amp; Intel · <strong>any AI model</strong> (OpenAI, Claude, Gemini, OpenRouter, local Ollama/LM Studio, or 100% offline <code>$0</code>) · built-in Swift MCP server.
  </p>

  <p>
    <a href="https://github.com/abdumannon-m/glider/releases/latest/download/Glider-macOS.dmg"><img src="https://img.shields.io/badge/Download-Glider%20for%20macOS%20(2.4%20MB)-2563eb?style=for-the-badge&logo=apple&logoColor=white" alt="Download Glider for macOS DMG" /></a>
  </p>

  <p>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-3b82f6?style=flat-square" alt="MIT License" /></a>
    <img src="https://img.shields.io/badge/macOS-14%2B%20(Apple%20Silicon%20%26%20Intel)-111827?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+ Apple Silicon and Intel" />
    <img src="https://img.shields.io/badge/Swift-5.10%2B%20Pure%20Native-f97316?style=flat-square&logo=swift&logoColor=white" alt="Pure Native Swift" />
    <a href="https://github.com/abdumannon-m/glider/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/abdumannon-m/glider/ci.yml?branch=main&style=flat-square&label=CI" alt="CI Status" /></a>
    <a href="https://abdumannon-m.github.io/glider/feedback.html"><img src="https://img.shields.io/badge/Feedback-Share%20Ideas-06b6d4?style=flat-square" alt="Share Feedback" /></a>
    <a href="CONTRIBUTING.md"><img src="https://img.shields.io/badge/PRs-Welcome-10b981?style=flat-square" alt="PRs Welcome" /></a>
  </p>

  <p>
    <a href="#install">Install</a> ·
    <a href="#glider-vs-freefall-vs-skydive">Compare</a> ·
    <a href="#four-execution-modes">Modes</a> ·
    <a href="#use-any-ai-model">Any Model</a> ·
    <a href="#use-from-other-agents-mcp">MCP Server</a> ·
    <a href="BENCHMARKS.md">Benchmarks</a> ·
    <a href="https://abdumannon-m.github.io/glider/feedback.html"><strong>Feedback Page</strong></a>
  </p>

  <br />

  <img src="docs/assets/glider-hero.svg" alt="Glider floating voice island, traveling blue border beam, split-screen workspace, and gliding wing pointer" width="840" />
</div>

---

## Install

### One-Line Verified Installer (Recommended — No `sudo`)

Downloads `Glider-macOS.dmg` (**2.4 MB**), verifies its **SHA-256** against the release's `SHA256SUMS` before mounting, installs to `/Applications` (or `~/Applications`), clears download quarantine, and opens Glider:

```sh
curl -fsSL https://abdumannon-m.github.io/glider/install.sh | sh
```

### Direct DMG Download

1. Download [**Glider-macOS.dmg**](https://github.com/abdumannon-m/glider/releases/latest/download/Glider-macOS.dmg) from [**Releases**](https://github.com/abdumannon-m/glider/releases/latest).
2. Drag `Glider.app` to `Applications`.
3. Because community releases are ad-hoc signed (not yet Apple-notarized), right-click `Glider.app` → **Open** on first launch (or use the one-line installer above).

### Build from Source (Pure Swift — No Python, No Node, No Xcode Required)

Requires only macOS 14+ and Xcode Command Line Tools (`xcode-select --install`):

```sh
git clone https://github.com/abdumannon-m/glider.git
cd glider
swift test                         # 65 pure-Swift unit tests (~0.02 s)
bash scripts/build-app.sh          # Builds ./build/Glider.app (5.5 MB)
open build/Glider.app
```

> **Tip for contributors:** Build with `GLIDER_STABLE_SIGN=1 bash scripts/build-app.sh` to create a local self-signed identity (`scripts/local-identity.sh`) so macOS keeps your Accessibility, Screen Recording, and Microphone switches across rebuilds without a paid Apple Developer account.

### First-Launch Welcome Wizard & Diagnostics

On first launch, Glider opens a guided 4-step **Welcome Wizard**:
1. Click **See it work first** to watch Glider's wing pointer demo with zero permissions and zero network calls.
2. Enable **Accessibility**, **Screen Recording**, and **Microphone** with live green checkmarks.
3. Stay **100% Local Only (`$0`)** or pick **OpenAI, Anthropic Claude, Google Gemini, OpenRouter, Ollama, or LM Studio** — with a plain-English **"What leaves your Mac"** disclosure.
4. Pick your default execution mode (`Drive`, `Background`, `Dry-run`, or `Guide`) and start talking or typing!

Check setup health anytime from Terminal (or from an AI coding agent):

```sh
/Applications/Glider.app/Contents/MacOS/Glider --doctor          # Plain-English status
/Applications/Glider.app/Contents/MacOS/Glider --doctor --ping   # Live provider latency test
cat ~/Library/Application\ Support/Glider/readiness.json         # Machine-readable readiness
```

---

## Glider vs. Freefall vs. Skydive

Glider is built from the ground up as a **single pure-Swift native macOS app** — combining Skydive's seamless floating voice UX, Freefall's open model freedom & trust modes, and native macOS performance without carrying a Python runtime or local WebSocket daemon.

| Feature | **Glider (`v1.0.0`)** | **Freefall (`v0.3.0`)** | **OpenAI Skydive** |
| --- | --- | --- | --- |
| **Open Source** | **Yes (MIT)** | Yes (MIT) | No |
| **App Footprint & Stack** | **2.4 MB DMG · 100% pure Swift** (zero Python, zero daemon) | ~150+ MB · Swift + Python WebSocket server + ONNX | Closed binary |
| **Mac Hardware** | **Apple Silicon & Intel Macs** (macOS 14+) | Apple Silicon only | macOS |
| **AI Model Choice** | **Any model**: OpenAI, Claude, Gemini, OpenRouter, Ollama, LM Studio, Custom, or **$0 Local** | Any model (via Python brain) | OpenAI only ($100+/mo plan) |
| **Mid-Sentence Streaming** | **Yes** — executes safe leading clauses *while you're still speaking* + follow-up queue | Waits for push-to-talk release, then streams planner lines | Yes |
| **Zero-Download Offline Voice & OCR** | **Yes** — built-in Apple Speech + Apple Vision OCR (0 MB download) | Requires 250 MB–1.1 GB ONNX model download | Cloud |
| **Local `$0` Window Splitting** | **Yes** — spoken half-screen splits, swap sides & verified geometry | No built-in window tiler | Partial |
| **Inline Live-Translating Dictation** | **Yes** — switch languages mid-sentence across 20+ languages + “Hey Glider” wake word | Push-to-talk single language | Yes |
| **Execution Modes** | **Drive · Background · Dry-run · Guide** | Drive · Background · Dry-run · Guide | Drive |
| **Private Single-App Mode & Per-App Notes** | **Yes** | Yes | No |
| **MCP Server for Coding Agents** | **Yes (`Glider --mcp`, pure Swift)** | Yes (`freefall mcp`, Python) | No |
| **Price** | **Free** (local is `$0`; BYOK pays only your model) | Free (BYOK) | ChatGPT Pro ($100+/mo) |

---

## Four Execution Modes

Switch modes with one click inside the floating island or Settings:

<div align="center">
  <img src="docs/assets/glider-modes.svg" alt="Glider four execution modes: Drive, Background, Dry-run, and Guide" width="840" />
</div>

- **Drive** *(default)*: Full hands-free mouse & keyboard control. Moving your pointer or typing hands control straight back to you.
- **Background**: Clicks and edits through macOS Accessibility (`AXPress` / `AXValue`) whenever supported so your cursor stays put while you work in another app.
- **Dry-run**: Plans commands, flies Glider's wing pointer, and displays a dashed cyan `"DRY RUN"` ring without posting a single click or keystroke.
- **Guide**: Answers *"How do I…?"* with visual circles, highlight boxes, curved arrows, and coaching steps — **never clicks or types**.

In every mode, **press `Esc` twice** within 1 second to stop everything immediately.

---

## Use Any AI Model (or None at All)

Simple commands (apps, websites, window splits, media keys, scrolling, tabs, visible controls) always resolve locally in **under 20 ms for `$0`**. For multi-step reasoning, visual tasks, Q&A, and live translation, pick any provider in **Settings**:

| Provider | Default Model | Detail Model | Key Required? |
| --- | --- | --- | --- |
| **Local Only** | Apple Speech + Vision OCR + `GliderCore` | — | **No (`$0`, offline)** |
| **OpenAI** | `gpt-6-luna` | `gpt-6.1-terra` | Yes (`OPENAI_API_KEY`) |
| **Anthropic Claude** | `claude-haiku-4-5` | `claude-sonnet-4-5` | Yes (`ANTHROPIC_API_KEY`) |
| **Google Gemini** | `gemini-2.5-flash` | `gemini-2.5-pro` | Yes (`GEMINI_API_KEY`) |
| **OpenRouter** | `google/gemini-2.5-flash` | `anthropic/claude-sonnet-4.5` | Yes (`OPENROUTER_API_KEY`) |
| **Ollama (Local)** | `qwen2.5vl:7b` | `qwen2.5vl:7b` | **No (100% local `127.0.0.1:11434`)** |
| **LM Studio (Local)** | `local-model` | `local-model` | **No (100% local `127.0.0.1:1234`)** |
| **Custom OpenAI-Compatible** | Any model ID (vLLM, DeepSeek, Groq, gateway) | Any model ID | Optional |

- Every adapter is a thin native Swift `URLSession` client — zero third-party SDKs.
- API keys live strictly in your **macOS login Keychain** (or env vars for CLI/MCP) — never in files or logs.
- Click **Test** right inside Settings to verify connectivity and live latency in milliseconds.

---

## Voice & Typing Controls

- **Speak or Type:** Trigger with your global shortcut (`⌃⌥Space` default, or switch to `⌃Space`, `⌃⇧Space`, `⌥Space`, `⌘⇧Space`), toggle **Push-to-Talk** (hold to speak, release to run), enable **“Hey Glider”** wake-word mode, or click the keyboard icon in the floating island to **Type-to-Ask** silently.
- **Spoken Replies:** Off by default (answers stay pinned cleanly in the non-focus-stealing reply card). Enable spoken answers in Settings using either **free offline macOS voice (`AVSpeechSynthesizer`)** or optional OpenAI natural voice.

### Commands to Try

| Category | Example Commands |
| --- | --- |
| **Windows & Splits (`$0`)** | *"Split screen Safari and Notes"* · *"Half screen Telegram, half screen Claude"* · *"Раздели экран Телеграм и Клод"* · *"Swap sides"* |
| **Streaming Chains** | *"Open Safari, open YouTube, and search for SpaceX"* (safe leading clauses start while you're still speaking) |
| **Guide Coaching** | *(In Guide mode)* *"How do I export a PDF?"* · *"Where is the share button?"* |
| **Live Multilingual Dictation** | *"I'm testing Glider right now, now continue in Russian how are you, now continue in Arabic see you tomorrow"* |
| **Media & YouTube** | *"Play music from A Star Is Born"* · *"Pause it"* · *"Turn up the volume"* · *"Mute"* · *"Next song"* |
| **Reading & Q&A** | *"Summarize this page"* · *"What does this email say?"* · *"Who is the CEO of Apple?"* |
| **Mid-Sentence Corrections** | *"Turn off Preview mode, no, Preview limits"* |

---

## Use from Other Agents (MCP)

Glider ships a built-in **pure-Swift MCP server** (`Glider --mcp`) over JSON-RPC 2.0 stdio — no Python environment needed.

**Claude Code:**
```sh
claude mcp add glider -- /Applications/Glider.app/Contents/MacOS/Glider --mcp
```

**Codex (`~/.codex/config.toml`):**
```toml
[mcp_servers.glider]
command = "/Applications/Glider.app/Contents/MacOS/Glider"
args = ["--mcp"]
```

**Cursor / Antigravity (`mcp.json`):**
```json
{
  "mcpServers": {
    "glider": {
      "command": "/Applications/Glider.app/Contents/MacOS/Glider",
      "args": ["--mcp"]
    }
  }
}
```

| MCP Tool | What It Does |
| --- | --- |
| `glider_status` | Permissions, frontmost app, active AI provider, execution mode, and displays |
| `glider_observe` | Ranked Accessibility UI elements (IDs, roles, coordinates) + optional readable text (skips passwords) |
| `glider_read_page` | Reads visible text from the active window |
| `glider_list_windows` | Lists running foreground apps, titles, and screen bounds |
| `glider_act` | Runs fast local commands through Glider (`dry_run: true` by default for safety) |
| `glider_guide` | Locates a visible UI target and returns its screen coordinates & coaching callout without clicking |

---

## Privacy & Safety by Default

- **Zero telemetry or analytics.**
- **Private Single-App Mode:** Lock Glider to one app in **Settings → Privacy** — `ScreenCaptureKit` captures *only* that app's windows and Glider refuses to switch elsewhere.
- **Per-App Notes:** Save short per-app style notes (e.g. `Mail → Sign emails 'Best, Sam'`) in **Settings → Privacy**. Notes are sent only when that app is active and never bypass confirmations.
- **Opt-in local session logs:** Voice/session recording is **off by default**. Enable it only when debugging or benchmarking (**Settings → Advanced** or `--record-session`).
- **Password fields are always skipped**, and three speed tiers (`Fast`, `Balanced`, `Careful`) guard risky actions. See [SECURITY.md](SECURITY.md) for details.

---

## Architecture

```mermaid
flowchart LR
    Input["Voice (Apple Speech / Whisper / Realtime) · Type-to-Ask · MCP"] --> Core["GliderCore (Pure Swift, 65 tests)"]
    Core -->|"Fast Local (<20 ms, $0)"| Gate["Execution Mode (Drive / Bg / Dry-run / Guide) & Safety Gate"]
    Core -->|"Unresolved + Smart Mode"| Router["Multi-Provider Swift Router (OpenAI · Claude · Gemini · OpenRouter · Ollama)"]
    Router --> Gate
    Gate --> Exec["macOS Executor (AX / CGEvent / Verified Window Manager)"]
    Exec --> UI["Floating Island · Border Beam · Wing Pointer · Guide Callouts · Reply Card"]
```

See [BENCHMARKS.md](BENCHMARKS.md) for measured binary footprints, offline test timings, and replay check results.

---

## We're Open to Improvements & Feedback!

Glider is built in the open for the community — **your feedback, bug reports, ideas, and Pull Requests directly shape what ships next.**

- 💬 **Dedicated Feedback Page (no GitHub account needed):** [**abdumannon-m.github.io/glider/feedback.html**](https://abdumannon-m.github.io/glider/feedback.html)
- 📋 **In-repo Feedback Guide:** See [**FEEDBACK.md**](FEEDBACK.md)
- 🐛 **Issues & Ideas:** Open a [**Bug Report**](https://github.com/abdumannon-m/glider/issues/new?template=bug_report.yml), [**Feature Request**](https://github.com/abdumannon-m/glider/issues/new?template=feature_request.yml), or [**User Feedback Issue**](https://github.com/abdumannon-m/glider/issues/new?template=feedback.yml)
- 📧 **Direct Email:** [**abdumannonmurodiy@gmail.com**](mailto:abdumannonmurodiy@gmail.com?subject=Glider%20Feedback)
- 🛠️ **Open a Pull Request:** Got a fix, new voice command, language pack, or improvement? Fork the repo, open a PR, and we'll take it from there! Read [**CONTRIBUTING.md**](CONTRIBUTING.md).

---

## License

Glider is released under the [**MIT License**](LICENSE). Use it, fork it, improve it, and share it freely.
