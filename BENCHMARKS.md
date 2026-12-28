# Glider Benchmarks & Verification

All numbers below are measured directly on macOS from this repository with reproducible local commands — no hand-waved estimates.

## 1.2 preview · Sustained visual tasks

The Swift suite includes grid projection, secondary displays, malformed decisions, change detection, recovery limits and ambiguous outcomes. The two visual checks below use the real Swift task loop and send JPEG requests to a **scripted loopback server** with a placeholder credential. The scripted moves and opponent replies exist only under `bench/visual`. No third-party model or personal chess account is required.

```sh
swift test
bash bench/replay_checks.sh
bash bench/visual/check.sh
# Opens a temporary foreground test window. Needs Screen Recording and Accessibility.
bash bench/visual/native.sh
```

- **In memory.** Generated practice positions exercise six drags and six delayed replies over 14 model requests. The harness suspends after the third move, restores image and action context, and requires surface approval again. Separate cases change the board during model inference and during approval. An interrupted drag must release exactly once at the last position.
- **Native.** A temporary AppKit window renders the same sequence. The test build restricts event delivery to the fixture PID. The fixture converts process-directed events to window coordinates and updates the board only after the expected drag. ScreenCaptureKit isolates this exact window. The stub checks that source and destination cells changed and that the next image contains an opponent response. Approvals are automated for the fixture only.

These are execution tests. The fixtures do not measure move quality, legal move selection, success in Apple Chess or a browser, remote costs or model latency. Window or focus changes interrupt a run.

**Preview results.** 168 Swift tests and 31 offline replays passed. Both visual harnesses completed all six drags and six opponent responses. The native run also exercised six per-drag approvals. An earlier run stopped when the fixture lost its target after five confirmed moves. The full standalone rerun passed without changing the focus checks.

### Live vision practice game

On 28 December 2026, Glider played White from the standard starting position against Sjeng, the computer opponent bundled with Apple Chess. OpenAI `gpt-6.1-terra` chose every White move from images and Glider’s visual task history. **Sjeng won by checkmate after 27...Rxe1#.** [Replay the saved PGN](bench/match/2026-12-28.pgn).

| Completed run | Result |
| --- | --- |
| Legal White moves | 27 of 27 attempted, no human corrections |
| Model requests | 29 including board location and result recognition |
| Median model request | 3.9 seconds |
| Estimated API cost using Glider’s pricing table | $0.123 |
| Verification | All 54 plies replayed legally, terminal position and result matched |

Two development runs stopped early. The first repeated board location. The second reached eight legal White moves, attempted illegal moves and stopped on a repeated click. The completed game began again from the starting position after the prompt, reasoning and square mapping changes. One game cannot establish a win rate.

The Swift harness runs the app’s `VisualRun`, `Router.inspectSurface`, image comparisons and gesture projection. It renders a practice board with recent moves and turn status. It hit-tests the projected mouse points in memory and automates approvals. The full game did not exercise native screen capture, Accessibility or a third-party window. Only the separate fixture above checks native input.

The Python referee uses `chess` to reject illegal input, auto-promote to a queen and end the game on a terminal position or claimable draw. It starts Sjeng for Black each turn and requests a move after 550 ms. No engine evaluation, legal-move list or machine-readable position goes to the model. These test dependencies stay outside the app.

Run on macOS with Sjeng installed and Glider’s OpenAI key available. The last command sends generated board images to OpenAI, may trigger a Keychain prompt and **incurs API charges**. The harness stops starting requests once estimated spending reaches $1 or usage is unknown. A final request can exceed that estimate. The usual 160-request and 20-minute task limits apply.

```sh
python3 -m venv .build/match/env
.build/match/env/bin/python -m pip install chess==1.11.2
# Verify the saved game locally, without API access
.build/match/env/bin/python bench/match/verify.py bench/match/2026-12-28.pgn
# Play a new paid game
bash bench/match/run.sh
```

Each run prints its own directory under `.build/match/` containing local frames, a decision log and `game.pgn`. The script checks the saved result after Glider finishes. A premature stop fails the benchmark.

## 1.1 preview 3 · 100 local workflows

Each layout has 10 switch commands, two edits, two focus changes, three chains and three required stops. Editor, mail, spreadsheet, calendar and browser are **test layouts**. The live path drives native AppKit checkboxes and text fields through macOS Accessibility in a temporary process. It does not open the corresponding applications or exercise speech, remote inference or web navigation.

```sh
bash bench/workflows.sh --offline    # In-memory control tree
bash bench/workflows.sh --live       # Temporary foreground window, needs Accessibility
bash bench/session/check.sh          # Loopback model stub and generated images
```

The runner compares all seven switches and both fields with the expected end state, checks focus for focus requests and requires a verification milestone for dispatched work. It also requires zero dispatch for a missing target in a chain, a denied edit, and a field changed by another writer during review. Latency starts at text submission and includes automated approval and polling. Percentiles use the nearest rank. The local agent must report zero API cost on every trial.

| Run | Verified tasks | Required stops | Wrong or partial | Median | p95 | API cost |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| In memory | 85/85 | 15/15 | 0 | 0.12 ms | 0.46 ms | $0 |
| Native Mac controls | 85/85 | 15/15 | 0 | 12.49 ms | 107.19 ms | $0 |

These are the five completed layouts from optimized builds. Some attempts stopped when macOS reported a covered or unfocused window. The fixture was moved to the side of the active display. After another interruption the first three complete layouts were retained and the calendar and browser layouts ran again. The table includes only complete layouts. The 85 live tasks alone had a median of 17.50 ms and a p95 of 108.03 ms.

The local model check sent four requests over one HTTP connection in this run. The stub inspected context in a follow-up question and a generated JPEG request, then checked that another scope had no prior context. It used a placeholder credential. Connection reuse on loopback does not predict a remote provider’s performance. The Swift tests cover motion, loading, expiry, context compaction and scope changes. A separate temporary Keychain entry was saved, loaded by a second process, updated and erased.

Raw results are written to `bench/results/workflows-offline.csv` and `bench/results/workflows-live.csv`. If the window loses focus, the runner aborts and keeps partial rows separately. Leave the fixture in front until it exits.

## Footprint & Build Metrics (`v1.0.0`, Release)

| Artifact | Size | Runtime Dependencies |
| --- | ---: | --- |
| `Glider-macOS.dmg` | **2.4 MB** | None (pure native Swift + macOS frameworks) |
| `Glider-v1.0.0-macos.zip` | **1.9 MB** | None |
| `Glider.app` (unpacked) | **5.5 MB** | Zero Python, zero Node, zero local daemon, zero extra STT weights |
| Published app architecture | `arm64` | Apple Silicon (macOS 14+) |

## Automated Offline Verification Suite

Run locally on any Mac with zero API keys and zero physical mouse/keyboard input:

```sh
swift test                    # 168 GliderCore tests
bash bench/replay_checks.sh   # 31 offline agent replays
```

### 1.1 preview 2 · Offline results on Apple M5, 27 December 2026

| Suite | Passed |
| --- | ---: |
| GliderCore unit tests | 148/148 |
| Offline agent replays | 27/27 |

The replays run the agent with a synthetic control tree. They prohibit physical input and do not exercise live speech recognition, browsers or remote providers. The Safari and recorded-command measurements below predate the 1.1 verification changes.

## Real Spoken Commands, Before and After

321 commands from one person's opt-in recordings were replayed as text through the command rules of `v1.0.0` and of the current code. The recordings are private, so only the totals are published.

| What settles the command | `v1.0.0` | Now |
| --- | ---: | ---: |
| The words alone | 170 | 198 |
| The words plus what is in front (*"play the third video"*, *"search for…"*, *"a little more"*) | 0 | 12 |
| Chat question | 4 | 4 |
| Not settled by the words | 147 | 107 |
| … of which the recording shows an AI model was used | **121** | **83** |

- The 38 commands that used a model and no longer need one had a recorded median of **2.2 s**. The same commands have not been timed again in the app; see the live check below for similar ones.
- Every command that the words already settled is still read the same way.
- This counts which path a command takes. It does not prove that each one succeeds. The rules were improved with these same recordings in view, so expect a smaller gain on someone else's commands.
- When no browser is in front, or a page hides its links, the 12 commands in the second row still fall back to a model.

### Live in Safari

`bash bench/live.sh` sends typed commands through the real app code to your real Safari, in its own tabs, without an AI model. Each result is checked against the page's own address, the tabs or the windows, not against Glider's message. Two runs on one Apple Silicon Mac, signed in to YouTube:

| Typed command | Done after |
| --- | ---: |
| *"open YouTube"* | 0.4 s |
| *"search for interstellar music"* (already on YouTube) | 0.4 s |
| *"play the third video"*, right after that search | 1.1 s |
| *"play the first video"* | 0.04 s |
| *"open the first result"* | 0.5–1.0 s |
| *"close the history of lighthouses tab"* | 0.07 s |
| *"open Safari, open YouTube, play Champions League final highlights"* | **2.3–3.0 s** |

All 30 commands in the two runs worked (13, then 17 after more were added). The first run ever, before a fix, had 11 of 13: Safari completed a half-typed address with an older one. Speech recognition time is not included, and these pages load at the speed of your connection.

### Reading a Page's Links

YouTube results page, signed out, one run each:

| Browser engine | Video titles read in | Opening the video |
| --- | ---: | --- |
| WebKit view (Safari's engine) | 35 headings, 523 ms, while the page was still loading | Pressing the link worked |
| Chrome (separate empty profile) | 35 headings, 33 ms | Chrome ignored the press, so Glider types the link's address instead (that step is not yet tested) |

## What the 31 replay checks verify

- A moved switch can be relocated within a chain. Another node with the same label stops the chain.
- An unsupported press can use one explicit value write to the same writable switch. A read-only switch stays unchanged.

- A partial transcript interrupts the active wait before final recognition. A typed inline correction skips the obsolete step.
- Nested interruptions restore each queue in reverse order. Dropping a task, stopping the stack and reaching the depth limit are separate replays.
- Timeline checks cover independent action durations, terminal states, clearing and delayed callbacks.
- A correction replaces an active wait or approval and clears obsolete steps. Stop blocks late actions.
- Paused work resumes only before dispatch in the original window.
- A timed-out press that takes effect later is recognized. An ignored press stops the chain. Both cases assert the number of presses.

- Partial spoken commands never execute prematurely (`StreamingClauseSplitter` only fires safe, reversible leading clauses once lookahead confirms clause boundaries).
- Stale switches, replaced fields, and lookalike controls are rejected before dispatch.
- Two-field form fills respect declined confirmations and report partial completion accurately.
- Mid-sentence self-corrections (*"Turn off Preview mode, no, Preview limits"*) discard stale preparation and only toggle uniquely identified targets.
- Window changes invalidate cached preparation and re-ground against the current window.
- Remembered control mappings remain app-scoped, still respect review gates, and can be erased in one click.

## Additional Benchmark Harnesses

```sh
# Live commands in your real Safari, no AI model (opens and closes its own tabs)
bash bench/live.sh

# Compare two local Glider checkouts side-by-side (isolated in-memory tree, no real input)
ISOLATED=1 bash bench/compare.sh /path/to/previous-glider > /tmp/glider-paired.csv
python3 bench/summarize.py /tmp/glider-paired.csv

# Verify spoken window-split utterances & live fixture window resizing
bash bench/layout_windows.sh

# Measure on-device Apple Speech recognition against synthetic WAV fixtures
bash bench/speech/run.sh 3

# Summarize opt-in local session logs (privacy-safe aggregate median & p95 latency + cost)
python3 bench/history.py
```
