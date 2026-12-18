# Changelog

All notable changes to **Glider** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
