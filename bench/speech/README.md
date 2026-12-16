# Speech test (Experiment 1, free local arm)

Times Glider from the **end of speech** to the **first correct action**, using recorded
clips instead of a live microphone, so the end of speech is known exactly.

```bash
bash bench/speech/run.sh          # 30 clips x 3 repeats x 2 arms, about 3 minutes, $0
```

- `make_clips.py` makes 30 clips with macOS `say` (24 plain, 3 with a mid-sentence pause,
  3 self-corrections) and finds where speech ends in each. To use your own voice, record over
  a clip with the same name (16-bit mono WAV) and run `make_clips.py --measure-only`.
- `Feeder.swift` is a tiny app that plays each clip into Apple's on-device recognizer at real
  speed, using Glider's own end-of-turn rule. macOS asks once to allow Speech Recognition.
- `SpeechProbe.swift` drives Glider's real local path against the benchmark test window and
  checks the checkbox state through Accessibility. Mouse events are never posted.
- Arms: `speech` (clip -> recognizer -> Glider) and `typed` (clean text -> Glider at once).
- `summarize.py` prints completion, wrong actions, recoveries, median/p90 time with a
  bootstrap interval, the time split (wait for silence, transcript, action), and a paired test.
- `test_speech.py` checks the speech-end finder and the statistics.

The fixture uses the Fast silence threshold and the incomplete-phrase rule. It waits for the final recognition result. It excludes the live microphone and paid Realtime path.
