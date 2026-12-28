# Changelog

All notable changes to **Glider** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.2.0](https://github.com/abdumannon-m/glider/releases/tag/v1.2.0) - 2026-12-28

### Visual control
- Separate surface discovery from move selection. Map named chess squares through the locked board orientation and request extra reasoning on supported OpenAI models.
- Add an opt-in vision benchmark against Sjeng with a separate rules checker, PGN output and recorded model latency.
- Route spoken and typed game, canvas and drag requests to a sustained Smart task in Drive mode.
- Capture one selected window continuously. Send recent visual evidence to the configured detail model and check for stale decisions.
- Project grid cells onto perspective surfaces and compare cell changes locally. Move selection stays with the model.
- Support bounded click and drag execution, opponent waits, checkpointed interruptions, request counts and cancellation during a drag.
- Add a loopback test with generated board images and an opt-in AppKit fixture with process-directed input.

### Screen feedback and AI sessions
- Watch local screen motion and page loading, then confirm stability with a fresh frame.
- Keep bounded AI context for the active app and provider. Offer opt-in Keychain storage between launches.
- Recover a moved switch by identity, handle unsupported presses with explicit writable values, and avoid duplicate background input after ambiguous responses.
- Show screen state, recovery steps and session controls in the island.
- Exercise 100 commands across five temporary control layouts through both the in-memory adapter and native macOS Accessibility.

### Interruptions and timeline
- Handle repeated corrections on partial speech, avoid repeating a replacement on final recognition and preserve follow-up clauses.
- Suspend up to eight eligible tasks with separate queues. Recheck the original window and settings before resuming.
- Show action, model and approval timing in the island. Clear completed entries without disturbing live timers.

### Live steering and verification
- Redirect a running task by voice or text. “Actually, open Notes” supersedes the old command, its queue and its pending approval.
- Pause one command before dispatch and resume it in the original window within 60 seconds.
- Wait for a named control to appear or disappear, optionally followed by another command.
- Check the requested destination, selected tab, app activation and supported control states. An unexpected destination or missing evidence stops the remaining steps.
- Recover from late Accessibility replies by observing the original control. Refocus an unreadable address bar once before submission. Never repeat a submitted URL on timeout.

### Added
- **Search any of 12 sites by voice** (*"search Amazon for desk lamps"*), with plain *"search for…"* staying on the site in front.
- **Pick from the page:** *"play the third video"*, *"open the first result"*, or by title. Glider reads the page's links on your Mac, with no AI model.
- **"Play …" starts the video:** Glider opens YouTube's results and starts the first video as soon as it appears, instead of waiting a fixed time and asking a model.
- **Close and quit:** *"close the pricing tab"*, *"close Notes"*, *"quit Music"*. A tab is closed only after Glider confirms it is the one in front.
- **"Again" and "a little more"** repeat the last scroll, zoom, volume or track step.
- **"Open YouTube in Chrome"** opens the browser you name; links otherwise stay in the browser in front.
- **"Exit full screen."** It used to look for an app called "exit".
- **Typed commands can hold several steps**, as spoken ones already could.
- **Bigger tools for the AI model:** `web_search`, `play_video`, `browser` and `media`, right-click, and up to six steps per reply.

- **`bench/live.sh`**, a live check that runs commands in your real Safari and verifies each one.

### Changed
- **Acts at a short pause** on commands that are already complete, while the microphone keeps listening.
- **Joins cut-off sentences:** after *"search for…"*, Glider waits for the rest instead of guessing.
- **Ignores stray words** such as *"oh"* unless they match something on screen.
- **Waits by watching** the window or page instead of sleeping for a fixed time.
- **Does not give up mid-task:** the model hears that a step had no effect and tries another way once, and finished steps are handed to the screenshot model.
- Messages say what happened (*"Clicked Compose."*) instead of *"Done."*

### Fixed
- *"Type in hello"* typed the word "in".
- Opening a page in the current tab could fail silently, or land on an older address, when Safari completed what Glider was typing. The address now goes in at once, and Glider checks that the page changed.
- *"Switch to Safari"* could be treated as text to dictate.

### Security
- **Private mode and Dry-run now cover every action**, including web searches, window splits and steps chosen by the AI model. Before, only a spoken *"open …"* was checked, so other commands could still leave the locked app.
- The Gemini key is sent in a header. It used to be part of the web address, which can end up in logs.

## [1.0.0] - 2026-12-18

### Added
- **Multi-Provider AI Brain (Pure Swift HTTP, Zero SDKs):** Use **OpenAI**, **Anthropic Claude**, **Google Gemini**, **OpenRouter**, **Ollama (Local)**, **LM Studio (Local)**, or **any OpenAI-compatible server** — or stay **100% Local Only ($0)** with no key. Includes per-provider macOS Keychain storage and a live **Test** connection button in Settings.
- **Four Execution Modes (`Drive`, `Background`, `Dry-run`, `Guide`):**
  - **Drive:** Full mouse & keyboard control with user takeover and `Esc×2` emergency stop.
  - **Background:** Acts via macOS Accessibility (`AXPress` / `AXValue`) so your pointer stays put while you keep working.
  - **Dry-run:** Flies Glider's wing pointer and draws dashed preview rings without posting clicks or keys.
  - **Guide:** Answers *"How do I...?"* with visual circles, highlight boxes, curved arrows, and coaching labels — never clicks or types.
- **Type-to-Ask Input Bar:** Click the keyboard button in the expanded island (or Menu Bar → **Type a command…**) to type commands silently without stealing focus while acting.
- **Customizable Global Shortcut & Push-to-Talk:** Pick from shortcut presets (`⌃⌥Space`, `⌃Space`, `⌃⇧Space`, `⌥Space`, `⌘⇧Space`) and choose **Toggle** or **Push-to-Talk** (hold to speak, release to run).
- **Free Offline Spoken Replies:** Choose native macOS on-device voice (`AVSpeechSynthesizer`) for `$0` offline spoken answers, or optional OpenAI natural voice (`gpt-4o-mini-tts`).
- **Guided First-Launch Welcome Wizard:** 4-step setup featuring zero-permission **"See it work first"** demo, live macOS permission indicators, AI provider selection with plain-English *"What leaves your Mac"* privacy disclosure, and mode picker.
- **Privacy Controls:** **Private Single-App Mode** (restricts ScreenCaptureKit and app switching to one chosen app) and **Per-App Notes** (`~/Library/Application Support/Glider/app-notes.json`, scoped strictly to the active app, never bypassing confirmations).
- **Native Swift MCP Server (`Glider --mcp`):** Zero-Python JSON-RPC 2.0 stdio MCP server exposing `glider_status`, `glider_observe`, `glider_read_page`, `glider_list_windows`, `glider_act` (dry-run by default), and `glider_guide` for Claude Code, Codex, Cursor, and Antigravity.
- **Diagnostics CLI (`Glider --doctor [--json|--ping]`) & `readiness.json`:** Plain-English permission, display, and provider diagnostics.
- **Effortless Distribution:** `Glider-macOS.dmg` (**2.4 MB**), `SHA256SUMS`, one-line verified installer (`curl -fsSL https://abdumannon-m.github.io/glider/install.sh | sh`), `scripts/local-identity.sh` for persistent source-build permissions, and Homebrew Cask template (`packaging/homebrew/glider.rb`).
- **Benchmarks & Expanded Tests:** Added `BENCHMARKS.md` and `V10Tests` (65 unit tests total, all passing).

## [0.6.0] - 2026-12-18

### Added
- **Initial public open-source release (MIT License)** as an open-source macOS alternative to Skydive.
- **Unified voice-first floating island**, traveling blue screen-edge beam, aerodynamic wing pointer, and non-focus-stealing persistent reply card.
- **Real-time streaming clause execution & always-listening queue** (`StreamingClauseSplitter`).
- **Multilingual voice, OCR, inline live-translating dictation**, optional **“Hey Glider”** wake word, verified split-screen window management, opt-in local session recording, and dedicated interactive [Feedback Page](https://abdumannon-m.github.io/glider/feedback.html).
