# Glider 0.6 for macOS

Glider is a voice-first Mac assistant. Click the floating Glider logo (or press Control–Option–Space) to start or stop talking. Hover over the logo to expand live status, voice bars, spoken words, Finish, and Settings. Press Escape twice to stop it.

- **Persistent reply card**: Informative answers stay pinned below Glider while you keep speaking, with a scrollable body, one-click Copy, and explicit Dismiss (`×`).
- **Real-time streaming & always-listening queue**: Long multi-action commands (e.g. “Open Safari, open YouTube, and search for SpaceX”) begin executing safe leading steps while you are still speaking, and follow-up commands spoken while Glider is thinking or working are heard and queued automatically.
- **Multilingual & Skydive-style assistant**: Supports English, Russian, and Auto (All) multilingual speech (`gpt-4o-mini-transcribe`), automatic multilingual screen OCR, short-term multi-turn conversation memory, hardware media & volume keys, one-shot YouTube auto-play, visible page reading & direct Q&A, natural spoken voice replies (`gpt-4o-mini-tts`), and optional “Hey Glider” wake-word mode.

**Glider automatically saves voice commands and session logs on this Mac. Fast mode can send messages without confirmation.** Both behaviors are intentional. Use Settings to change the action speed or open the logs.

## Session recording

Each normal launch creates a session. Microphone audio is saved in WAV files for voice turns while listening. Live voice can also save reply audio. The JSON Lines log includes partial and final text, app context, decisions, action details, approvals, timings and estimated API cost. Starting a session does not itself turn on the microphone. Stop ends active listening. Quitting closes the session.

New sessions go to `~/Library/Application Support/Glider/voice-sessions/`. The `GLIDER_RECORD_DIR` environment variable or `--record-session /path/to/folder` selects another directory. The flag only sets the location. Earlier Antigravity logs remain under `~/.gemini/antigravity/scratch/glider-workspace/voice-sessions/`.

New session folders are owner-only. Some key patterns and sensitive field commands are masked in the text log. Audio and ordinary dictated text may contain private information. Keep the folders private. Glider keeps them until you remove them. Settings → Open session logs reveals the current folder in Finder.

Run `python3 bench/history.py` to summarize the current and earlier session directories without printing commands. Run `python3 bench/analyze_voice_session.py` for a detailed latest-session report, including text, or supply a session folder. Dispatch means an action was attempted. Verification is tracked separately and does not prove the entire task succeeded.

## Modes

| Mode | What it uses |
|---|---|
| Local only | Apple on-device speech, Accessibility, Vision and local routing. No model API calls. Web shortcuts still open the requested service. |
| Smart (default) | Tries local commands first. Without a key it stays local. With an OpenAI key, unresolved requests may send command text, action history, open app names, labels and coordinates or an image to OpenAI. Smart mode can also invoke native `open_app`, `open_url`, and `arrange_windows` tools directly inside multi-step tasks. A screen map request sends up to 48 ranked elements (spanning visible split-view halves when needed). Visual fallback can send the window or the full display. Luna is the default and can request Terra for more visual detail. |
| Live voice | An OpenAI Realtime session. Requires a key and screen capture permission. Audio and requested screen context go to the service. Switch to Smart or Local only for local command shortcuts. |

Fast mode uses a 460 ms silence target for complete requests and extends the wait for incomplete speech. It permits ordinary actions including sending messages without confirmation. It asks for recognized destructive, payment and account actions. Balanced adds review for risky actions such as sending. Careful adds review and target checks for clicks and keyboard actions. No keyword or model policy identifies every consequential action.

Use Finish for manual dictation. Turn off “Keep listening after each command” for one turn at a time. “Prepare screen text while speaking” enables local screen preparation in Local only and Smart. Preparation never runs a partial command. When a review appears, Cancel or Escape declines. Allow and Return become active after one second. Unanswered prompts time out after 30 seconds.

## Commands to try

- “Split the screen with Claude and Gemini.” Gemini means Antigravity on this Mac. Explicit sides, “Half screen Telegram, half screen Claude”, Russian “Раздели экран Телеграм и Клод”, and pairs of known app names without “and” also work. “Swap sides” reverses the two windows.
- “Open Safari, open YouTube, and search for SpaceX” — starts opening Safari and YouTube while you are still finishing the sentence.
- “Play music from A Star Is Born”, “Включи музыку из фильма A Star Is Born”, “Pause it”, “Turn up the volume”, “Mute”, “Next song”.
- “Summarize this page”, “Who is the CEO of Apple?” — answers stay pinned in the reply card until dismissed, and can be read aloud with natural voice in Settings.
- “Switch to Telegram”, “Switch to tab Roadmap”, “Find in page pricing”, “Search Mail for invoices”, “Search files for roadmap”, “Reveal result 2”.
- “List controls”, “Point at control 2”, “Click control 2”. Numbered targets expire when their window changes.
- “Enable preview mode then focus Project field”. Chains support up to five distinct targets. Completed steps remain in place if a later step stops.
- “Turn off Preview mode, no, Preview limits”. A correction needs two uniquely identified switches. The last target wins.
- “Fill fields Project = Spring | Author = Ada”. Review each write. Keep secrets out of commands.

Glider now checks the measured position and size of both windows before reporting a successful split. Some apps enforce minimum widths or do not allow resizing. A changed window, missing target or unavailable permission can stop execution. Check the result before repeating any unverified action.

## Build and test

Use a recent macOS SDK with Swift and FoundationModels support. The deployment target is macOS 14. Enable Accessibility for controls, Screen Recording for visual commands, and Microphone and Speech Recognition for dictation.

```sh
swift test
bash scripts/build-app.sh
open build/Glider.app
```

The build uses an available Apple Development signing identity or falls back to ad hoc signing. macOS may ask for permissions again. Keys belong in Settings or Keychain, never in this project.

```sh
bash bench/replay_checks.sh
ISOLATED=1 bash bench/compare.sh /path/to/Glider-0.5 > /tmp/glider-paired.csv
python3 bench/summarize.py /tmp/glider-paired.csv
bash bench/layout.sh /path/to/Glider-0.5
bash bench/layout_windows.sh
bash bench/speech/run.sh 3
bash bench/panel/shots.sh /tmp/glider-panel
```

The isolated comparison uses an in-memory tree with physical input disabled. The layout parser replay checks five known utterances. The window test resizes two temporary fixture windows. The speech test feeds synthetic clips to on-device recognition and checks the fixture controls. The last three commands display local test windows. Run them one at a time. Session logs and personal recordings are excluded from release archives.
