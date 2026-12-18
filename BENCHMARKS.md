# Glider Benchmarks & Verification

All numbers below are measured directly on macOS from this repository with reproducible local commands — no hand-waved estimates.

## Footprint & Build Metrics (`v1.0.0`, Release)

| Artifact | Size | Runtime Dependencies |
| --- | ---: | --- |
| `Glider-macOS.dmg` | **2.4 MB** | None (pure native Swift + macOS frameworks) |
| `Glider-v1.0.0-macos.zip` | **1.9 MB** | None |
| `Glider.app` (unpacked) | **5.5 MB** | Zero Python, zero Node, zero local daemon, zero extra STT weights |
| Supported Mac Architectures | `arm64` & `x86_64` | Apple Silicon **and** Intel Macs (macOS 14+) |

## Automated Offline Verification Suite

Run locally on any Mac with zero API keys and zero physical mouse/keyboard input:

```sh
swift test                    # 65 unit tests across GliderCore (~0.02 s total)
bash bench/replay_checks.sh   # 13 end-to-end replay safety & stale-target checks
```

### Latest Local Results (`v1.0.0`)

| Suite | Checks | Pass Rate | Wall Time |
| --- | ---: | ---: | ---: |
| `GliderCoreTests` (`swift test`) | 65 tests | **100% (65/65)** | **0.020 s** |
| Offline Replay Safety Checks (`bench/replay_checks.sh`) | 13 scenarios | **100% (13/13)** | ~6.7 s (incl. release compile) |

### What the 13 Replay Checks Verify

- Partial spoken commands never execute prematurely (`StreamingClauseSplitter` only fires safe, reversible leading clauses once lookahead confirms clause boundaries).
- Stale switches, replaced fields, and lookalike controls are rejected before dispatch.
- Two-field form fills respect declined confirmations and report partial completion accurately.
- Mid-sentence self-corrections (*"Turn off Preview mode, no, Preview limits"*) discard stale preparation and only toggle uniquely identified targets.
- Window changes invalidate cached preparation and re-ground against the current window.
- Remembered control mappings remain app-scoped, still respect review gates, and can be erased in one click.

## Additional Benchmark Harnesses

```sh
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
