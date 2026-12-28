<div align="center">
  <img src="Resources/GliderLogo.png" alt="Glider logo" width="96" height="96" />

  <h1>Glider</h1>

  <p><strong>The pure-Swift, open-source voice-first macOS assistant — an ultra-light alternative to Skydive &amp; Freefall.</strong></p>

  <p>
    Talk (or type), and your Mac glides. <strong>2.4 MB native macOS DMG</strong> · zero Python · Apple Silicon download · <strong>any AI model</strong> (OpenAI, Claude, Gemini, OpenRouter, local Ollama/LM Studio, or 100% offline <code>$0</code>) · built-in Swift MCP server.
  </p>

  <p>
    <a href="https://github.com/abdumannon-m/glider/releases/latest/download/Glider-macOS.dmg"><img src="https://img.shields.io/badge/Download-Glider%20for%20macOS%20(2.4%20MB)-2563eb?style=for-the-badge&logo=apple&logoColor=white" alt="Download Glider for macOS DMG" /></a>
  </p>

  <p>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-3b82f6?style=flat-square" alt="MIT License" /></a>
    <img src="https://img.shields.io/badge/macOS-14%2B%20(Apple%20Silicon)-111827?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+ Apple Silicon" />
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

## 1.2 preview · Play a practice game or work on a canvas

Choose **Settings → Engine → Smart** and **Drive**. Configure a vision model that accepts multiple images in the same request. Glider uses the provider’s detail model for these tasks. Allow Accessibility and Screen Recording. Keep the full window on one display.

| Say or type | Behavior |
| --- | --- |
| “Play chess” | Use the active Chess app or a browser window with chess in its title. Otherwise open Apple Chess. |
| “Play chess here as Black” | Use the visible board. Specify your side if the orientation is ambiguous. |
| “Play this game” | Identify a grid or canvas in the focused window. |
| “Visual task: move the blue tiles into the tray” | Work within a selected surface, inspecting the result after each gesture. |
| “Drag the star to the circle” | Locate both points within the same canvas. |
| “Pause task” and “Resume task” | Save a checkpoint between confirmed gestures. Resume in the original window within one minute and approve the area again. |
| “Stop” or Esc twice | Cancel the task and discard its visual context. |

**Try a practice game against a computer.** Have the board ready, or use the current game in Apple Chess. Approve sending images to the selected provider, then check that the highlighted area matches the board before allowing input. Use Careful mode to review each gesture. If a setup dialog or game chooser is open, finish setup first. Use a practice setting where AI assistance is permitted.

Glider keeps a local stream of the selected window and sends selected observations to the model. It can compare the current window, a close-up and a previous close-up, plus changed cells and recent action results. The model chooses the moves. Glider translates grid cells to points on the screen, including tilted boards, and performs a click or drag. It can wait for another player, discard stale plans or switch gestures after a clearly rejected input. If the result is uncertain, it stops.

The expanded island shows the action count and model requests. Each task is limited to **20 minutes or 160 model requests**, including resumed work. Remote calls may incur charges. Visual memory stays in RAM and is excluded from the optional Keychain text history. The separate Live voice engine does not run this loop.

**Preview limits.** A model can misread a board, choose an illegal move or misjudge the result. The app has no chess engine or rule validator. In one [live vision benchmark](BENCHMARKS.md#live-vision-practice-game), Glider played 27 legal moves as White on an isolated practice board and recognized checkmate when Sjeng won. Results can vary by model, position and app.

## 1.1 preview 3 · Screen feedback, AI sessions and recovery

These features are in the development build. The published 1.0 downloads predate them.

**Screen feedback.** For visual input without a readable control state, Glider watches local grayscale thumbnails and the target area. The island shows movement or loading while the screen settles. A final fresh image confirms stability. Only a separate check of the requested outcome can verify a control. A timeout stops the sequence.

**AI sessions.** Ask a question in **Smart**, then ask a follow-up in the same app. Glider sends a bounded summary of up to eight recent requests and results with supported AI calls. Older turns get shorter and each expires after 30 minutes. The app, provider, endpoint, model settings and account must match. The separate Live voice connection and Private mode do not use this history.

**Resume after quitting** is off by default. Enable **Resume AI session after quitting** in Settings and save to keep the short text history in this Mac’s Keychain. Quit normally to preserve it. Choose **New session** in the expanded island, **Forget AI session** in Settings, or **Stop** to clear it. Turning off persistence also clears the saved copy. Screenshots, audio and API keys are excluded from this history. Text input and common sensitive patterns are filtered, but free-form questions or answers can still include private information. Review what you send to your provider. Debug recordings have separate settings.

**Recovery.** The timeline shows when Glider refreshes a failed capture, changes from the screen map to visual analysis, or relocates a switch after a layout change. An unsupported press on a writable switch can use the requested value directly. An uncertain press never triggers this fallback. Glider checks identity and state again, allows two recovery steps per command and stops when the result remains unclear.

Run the [100-workflow benchmark](BENCHMARKS.md) on an in-memory control tree or a temporary Mac window.

### Change course while Glider works

In **Local only** or **Smart**, type a command or use continuous dictation. While a task runs, try one of these instructions.

| Say or type | What happens |
| --- | --- |
| “Actually, open Notes” | Cancel the current turn, dismiss its approval and drop its queued steps. Start the new instruction. |
| “Actually, the second one” | Change an active request for the third video or result to the second. |
| “Open Safari, actually open Telegram” | Withdraw an earlier plan as soon as the correction is heard. Only the replacement is eligible to start at the next short pause. |
| “Interrupt with open Calculator” | Suspend eligible work and start a separate task. You can also say “Open Calculator first, then come back”. |
| “Scratch that” | Cancel the current task. If it interrupted another task, try to resume the previous one. |
| “Drop previous task” | Remove the most recently suspended task and its queue. Leave the current task running. |
| “Pause task” and “Resume task” | Pause and resume explicitly. The timeline also shows a resume button when tasks are paused. |
| “Wait for Save to appear then open Notes” | Check the focused window for a named, enabled Accessibility control. Continue after two matching scans. |
| “Wait for Retry to disappear” | First observe the control, then confirm its absence in two complete scans. |
| “Stop” | Stop Glider and clear pending work. |

**Speech corrections.** On-device dictation sends partial transcripts. “Actually” and “instead” can cancel obsolete work before the sentence ends. A complete, reversible replacement may run at a short pause. Commands that need a final transcript or approval still wait. Cloud transcription with only a final result cannot steer early. The separate **Live voice** engine keeps its existing interruption behavior. No correction can undo input that already reached another app.

**Nested tasks.** Up to eight paused tasks retain their own pending steps for 60 seconds each. Glider can replan a command only before it dispatches input. If an action may already have happened, Glider cancels it without saving it for replay. After the interrupting task verifies its result, Glider checks the original window and execution settings before resuming the newest eligible task. If the window changed, return to the original window before asking to resume. Stop clears every level.

**Timeline.** Hover over the island to see the latest actions, model requests and approvals. The newest rows appear first. Running times update every tenth of a second. A command duration includes its actions, and action times include nested work such as an approval. These times overlap. “Finished” means the call returned. “Verified” indicates that Glider recorded a verification milestone. The panel keeps up to 60 entries in memory, using action categories instead of transcripts and field contents. Click Timeline to collapse it or Clear to remove completed rows.

Control waits time out after eight seconds. They work with labels exposed through macOS Accessibility. Web pages, canvas content and custom controls may expose very little. Glider stops on an unconfirmed destination, including unexpected redirects. A confirmed URL means the page was reached. It does not establish that a video started playing.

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
swift test                         # run the GliderCore tests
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
| **Mac Hardware** | **Apple Silicon download** (macOS 14+) | Apple Silicon only | macOS and Windows |
| **AI Model Choice** | **Any model**: OpenAI, Claude, Gemini, OpenRouter, Ollama, LM Studio, Custom, or **$0 Local** | Any model (via Python brain) | OpenAI |
| **Mid-Sentence Streaming** | **Yes** — executes safe leading clauses *while you're still speaking* + follow-up queue | Checks partial speech and starts once the request is complete; opt-in Live mode (preview) acts while you talk | Yes |
| **Zero-Download Offline Voice & OCR** | **Yes** — built-in Apple Speech + Apple Vision OCR (0 MB download) | Requires 250 MB–1.1 GB ONNX model download | Cloud |
| **Local `$0` Window Splitting** | **Yes** — spoken half-screen splits, swap sides & verified geometry | No built-in window tiler | Partial |
| **Inline Live-Translating Dictation** | **Yes** — switch languages mid-sentence across 20+ languages + “Hey Glider” wake word | Push-to-talk single language | Yes |
| **Execution Modes** | **Drive · Background · Dry-run · Guide** | Drive · Background · Dry-run · Guide | Guidance and control |
| **Private Single-App Mode & Per-App Notes** | **Yes** | Yes | No |
| **MCP Server for Coding Agents** | **Yes (`Glider --mcp`, pure Swift)** | Yes (`freefall mcp`, Python) | No |
| **Price** | **Free** (local is `$0`; BYOK pays only your model) | Free (BYOK) | [Current plan availability](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows) |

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
| **Streaming Chains** | *"Open Safari, open YouTube, and play the match highlights"* (safe leading clauses start while you're still speaking; typed commands can hold several steps too) |
| **Web Search (`$0`)** | *"Search Amazon for desk lamps"* · *"Look up tide tables on Wikipedia"* · *"Search for jazz piano"* (stays on the site you are on) |
| **Pick from the Page (`$0`)** | *"Play the third video"* · *"Open the first result"* · *"Play the video about volcanoes"* |
| **Tabs & Apps (`$0`)** | *"Close the pricing tab"* · *"Close Notes"* · *"Quit Music"* · *"Open YouTube in Chrome"* · *"Exit full screen"* |
| **Say It Again (`$0`)** | *"Scroll down a little"* → *"A little more"* · *"Again"* |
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

## How Glider Handles a Command It Has Never Seen

1. **Words first.** `GliderCore` resolves everyday commands without any AI model.
2. **Then the page.** For *"the third video"* or *"the first result"*, Glider reads the links on the page in front through macOS Accessibility. Nothing leaves your Mac.
3. **Then a model, with bigger tools.** Anything else goes to the AI model you chose. It can call whole actions (`web_search`, `play_video`, `browser`, `media`, `open_app`) and plan up to six steps in one reply, so an unfamiliar request needs fewer round trips.
4. **Then the pixels.** If the labels on screen are not enough, the steps already done are handed to a screenshot model instead of starting over.

Known gaps, and good places to help: *"the video with the green car"* always needs a screenshot, *"make it full screen"* resizes the window rather than the video, and model replies are not streamed yet.

---

## Architecture

```mermaid
flowchart LR
    Input["Voice (Apple Speech / Whisper / Realtime) · Type-to-Ask · MCP"] --> Core["GliderCore (Pure Swift, 168 tests)"]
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

## Thanks

Glider's code is its own, but these open-source projects shaped how it works: [Wingsuit](https://github.com/loperdev/wingsuit) (open the results page, then pick the obvious match; larger checked batches) and [Freefall](https://github.com/walidboulanouar/freefall) (execution modes, and writing failures down in public).

---

## License

Glider is released under the [**MIT License**](LICENSE). Use it, fork it, improve it, and share it freely.
