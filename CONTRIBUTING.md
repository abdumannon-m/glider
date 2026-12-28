# Contributing to Glider

Thank you for your interest in contributing to **Glider** — the open-source, voice-first macOS assistant and open-source alternative to Skydive.

Glider is actively developed in the open and **wide open to improvements** of every kind: new local voice intents, multilingual support, better Accessibility / OCR grounding, UI polish, bug fixes, docs, and feedback. Open a Pull Request or Issue and we'll take it from there.

---

## Ways to Contribute

You don't need to be a Swift expert to help make Glider better:

- **Share feedback or ideas** on the [Feedback Page](https://abdumannon-m.github.io/glider/feedback.html), in [FEEDBACK.md](FEEDBACK.md), or by emailing [abdumannonmurodiy@gmail.com](mailto:abdumannonmurodiy@gmail.com).
- **Report bugs** using the [Bug Report template](https://github.com/abdumannon-m/glider/issues/new?template=bug_report.yml).
- **Propose improvements or Skydive-parity features** using the [Feature Request template](https://github.com/abdumannon-m/glider/issues/new?template=feature_request.yml).
- **Add new voice commands, app aliases, or languages** in `Sources/GliderCore/NaturalIntent.swift` and `Sources/GliderCore/QuickIntent.swift`.
- **Improve documentation, tutorials, or benchmarks**.
- **Submit a Pull Request** — small, focused PRs are reviewed quickly and gladly merged.

---

## Teach Glider a Phrase It Got Wrong

The most useful small contribution, and a good first one:

1. **Write the test first.** Add the phrase and the result you expect to `Tests/GliderCoreTests/RecordedMistakesTests.swift`, then run `swift test` and watch it fail.
2. **Fix the rule.** Everyday commands live in `NaturalIntent.swift`, searching and picking in `WebCommands.swift`, pauses and stray words in `Listening.swift`, and splitting several commands in `StreamingClauses.swift` (all in `Sources/GliderCore`).
3. **Add a phrase that must *not* match**, so the rule stays narrow. When the words are not enough, return `nil`: the page or the AI model takes over.

To add a search site, add one line to `SearchSite.all` in `WebCommands.swift`.

**Never paste your own recordings into a test, issue or pull request.** Rewrite the phrase with invented names: recordings can contain messages and passwords.

---

## Project Architecture

Glider is split into clean Swift Package Manager targets so core intent, routing, and safety logic can be tested without launching UI:

```text
Sources/
├── GliderCore/      # Pure Swift logic (no AppKit UI): intent parsing, streaming clauses,
│                    # screen map ranking, window commands, safety policy, pricing, redaction
├── Glider/          # macOS app: floating SwiftUI island, border-beam overlay, Accessibility
│                    # & Vision capture, speech dictation, executor, OpenAI Smart/Live routing
└── GliderFixture/   # Minimal test window target for verifying pointer accuracy & window layouts
Tests/
└── GliderCoreTests/ # Fast unit test suite (`swift test`, runs in <1s)
bench/               # Offline replay checks, synthetic screen grounding, & speech benchmarks
docs/                # GitHub Pages site (landing page + interactive Feedback page)
```

---

## Local Development Setup

### Prerequisites

- **macOS 14.0 (Sonoma)** or later
- **Xcode 15.3+** or Swift 5.10+ command-line toolchain

### Fork, Clone, Build & Test

```sh
# 1. Fork the repo on GitHub, then clone your fork
git clone https://github.com/<your-username>/glider.git
cd glider

# 2. Run the unit test suite (fast, pure Swift)
swift test

# 3. Build the macOS app bundle (./build/Glider.app)
bash scripts/build-app.sh

# 4. Launch Glider
open build/Glider.app
```

> **Tip:** `scripts/build-app.sh` automatically signs with your first local `Apple Development` certificate if available (so macOS preserves Accessibility & Screen Recording permissions across rebuilds), or falls back to ad-hoc signing (`GLIDER_ADHOC=1 bash scripts/build-app.sh`).

### Optional Benchmark & Replay Checks

```sh
# Offline replay checks (no UI or API keys required)
bash bench/replay_checks.sh
bash bench/workflows.sh --offline
bash bench/visual/check.sh     # generated positions and an in-memory event sink
bash bench/session/check.sh    # localhost only, no account required

# Synthetic window layout test (opens two temporary fixture windows)
bash bench/layout_windows.sh

# On-device speech recognition test
bash bench/speech/run.sh 3
```

---

## Pull Request Guidelines

1. **Create a feature branch** from `main`:
   ```sh
   git checkout -b feat/your-improvement
   ```
2. **Keep changes focused**: One bug fix or feature per PR makes reviews fast and clear.
3. **Add unit tests** in `Tests/GliderCoreTests/` whenever changing intent parsing, routing, safety rules, or window layout logic.
4. **Verify before opening the PR**:
   - `swift test` passes with zero failures.
   - `bash scripts/build-app.sh` compiles cleanly.
   - Never commit API keys, personal session recordings, or machine-specific paths.
5. **Open your Pull Request** against `main` using the PR template — describe *what* changed, *why*, and how you tested it.

---

## Code of Conduct

Please note that this project follows our [Code of Conduct](CODE_OF_CONDUCT.md). By participating, you agree to keep this community welcoming, respectful, and constructive.

Questions? Reach out anytime at [abdumannonmurodiy@gmail.com](mailto:abdumannonmurodiy@gmail.com) or open a GitHub Issue.
