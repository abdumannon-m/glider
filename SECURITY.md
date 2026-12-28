# Security & Privacy Policy

Because Glider interacts with macOS Accessibility, Screen Recording, and Microphone APIs, we take security and user privacy seriously.

## Privacy Architecture

- **Local-first by default:** Simple app launches, window tiling/splitting, media controls, scrolling, browser navigation, and on-device OCR/Accessibility control matching run locally on your Mac with zero network calls.
- **Bring Your Own Key (BYOK):** Your optional OpenAI API key is stored exclusively in the macOS login Keychain (`app.glider.openai`) — never written to disk, config files, or logs.
- **Opt-in local session recording:** Voice audio and session logs are **off by default**. If you explicitly enable recording in **Settings → Advanced** (or via `--record-session`), files are stored strictly locally in owner-only (`0700`) folders under `~/Library/Application Support/Glider/voice-sessions/` with sensitive key patterns redacted.
- **Action guardrails:** Destructive, payment, and account actions require confirmation even in Fast mode; Balanced and Careful modes expand confirmation prompts to messaging, clicks, and keyboard actions.

## Visual tasks and session history

Glider sends selected window images and recent action context to the configured vision provider. Check the highlighted window and close sensitive content before granting access. Remote providers may charge for requests and apply their own retention policies.

Smart can keep a short text history for follow-up requests in the same app. Saving it in the login Keychain between launches is optional. Choose **Forget AI session** in Settings to clear it. Treat free-form text as potentially sensitive.

## Supported Versions

| Version | Supported |
| --- | --- |
| `1.2.x` | Yes |
| `0.6.x` | Yes |
| `< 0.6` | No |

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security or privacy vulnerabilities.

Instead, report them responsibly using one of these methods:

1. **GitHub Private Vulnerability Reporting** via the **Security → Advisories** tab on this repository (preferred when enabled).
2. **Direct Email** to [abdumannonmurodiy@gmail.com](mailto:abdumannonmurodiy@gmail.com) with the subject `[Glider Security] <short summary>`.

Please include:
- A clear description of the vulnerability and potential impact
- Steps to reproduce or a proof of concept
- Affected Glider and macOS versions

We aim to acknowledge reports within 48 hours and work with you on a timely fix and coordinated disclosure.
