# Changelog

All notable changes to **Glider** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.6.0] - 2026-12-18

### Added
- **Public open-source release (MIT License)** as an open-source macOS alternative to Skydive.
- **Unified voice-first floating island** with live voice waveform, expandable hover bar, traveling blue screen-edge beam, and Glider wing pointer overlay.
- **Persistent reply card** for Q&A, summaries, and page reading with scrollable content, copy, and dismiss controls without stealing keyboard focus from active apps.
- **Real-time streaming clause execution & always-listening queue** — starts safe leading actions while you finish long multi-step commands and queues follow-ups automatically.
- **Multilingual support** — English, Russian, and Auto multilingual voice transcription (`gpt-4o-mini-transcribe`), multilingual screen OCR, inline language switching during dictation, and optional natural spoken replies (`gpt-4o-mini-tts`).
- **Optional “Hey Glider” wake-word mode** with follow-up conversation window.
- **Native window management & split-view awareness** — spoken half-screen splitting, swapping sides, tiling, and verified window bounds checks.
- **Three operating modes & three safety speeds** — `Local only` ($0, fully offline), `Smart` (local-first + OpenAI BYOK fallback), and `Live voice` (OpenAI Realtime API), paired with `Fast`, `Balanced`, and `Careful` confirmation policies.
- **Opt-in local session recording** — disabled by default for privacy; toggleable in **Settings → Advanced** or via `--record-session`.
- **Community & feedback infrastructure** — dedicated interactive [Feedback Page](https://abdumannon-m.github.io/glider/feedback.html), in-app Feedback & GitHub links, issue forms, PR template, and CI workflows.
