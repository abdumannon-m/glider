#!/usr/bin/env python3
"""Analyze a recorded Glider voice test session (session.jsonl + turn-*.wav)."""
from collections import Counter
import json
import math
from pathlib import Path
import statistics
import struct
import sys
import wave


def inspect_wav(path: Path):
    if not path.exists():
        return None
    try:
        with wave.open(str(path), "rb") as w:
            sr = w.getframerate()
            ch = w.getnchannels()
            sw = w.getsampwidth()
            nframes = w.getnframes()
            raw = w.readframes(nframes)
    except Exception as exc:
        return {"error": str(exc)}
    duration = nframes / sr if sr else 0.0
    if sw != 2 or not raw:
        return {"duration_s": duration, "sample_rate": sr, "channels": ch, "rms_dbfs": None, "peak": 0.0}
    count = len(raw) // 2
    samples = struct.unpack(f"<{count}h", raw[: count * 2])
    peak = max((abs(s) for s in samples), default=0) / 32768.0
    rms = math.sqrt(sum(s * s for s in samples) / max(1, count)) / 32768.0
    dbfs = 20.0 * math.log10(rms) if rms > 1e-9 else -120.0
    return {
        "duration_s": duration,
        "sample_rate": sr,
        "channels": ch,
        "rms_dbfs": round(dbfs, 1),
        "peak": round(peak, 3),
    }


def pct95(vals):
    s = sorted(vals)
    return s[math.ceil(0.95 * len(s)) - 1]


def fmt_stats(vals):
    if not vals:
        return "—"
    return f"median {statistics.median(vals):.1f} ms · p95 {pct95(vals):.1f} ms (n={len(vals)})"


def resolve_session_dir(arg):
    if arg:
        p = Path(arg).expanduser().resolve()
        return p.parent if p.is_file() else p
    import os
    default_root = Path(os.environ.get("GLIDER_RECORD_DIR") or Path.home() / "Library/Application Support/Glider/voice-sessions")
    if not default_root.exists():
        default_root = Path.home() / ".gemini/antigravity/scratch/glider-workspace/voice-sessions"
    sessions = sorted(
        [d for d in default_root.glob("session-*") if (d / "session.jsonl").exists()],
        key=lambda d: d.stat().st_mtime,
        reverse=True,
    )
    if not sessions:
        sys.exit(f"No recorded sessions found in {default_root}")
    return sessions[0]


def main():
    session_dir = resolve_session_dir(sys.argv[1] if len(sys.argv) > 1 else None)
    log_path = session_dir / "session.jsonl"
    if not log_path.exists():
        sys.exit(f"Missing {log_path}")

    events = [json.loads(line) for line in log_path.read_text(encoding="utf-8").splitlines() if line.strip()]
    start = next((e for e in events if e.get("type") == "session_start"), {})
    end = next((e for e in events if e.get("type") == "session_end"), {})
    turns = [e for e in events if e.get("type") == "turn_end"]
    diagnostics = [e for e in events if e.get("type") == "diagnostic"]
    partials_by_turn = {}
    for e in events:
        if e.get("type") == "partial":
            partials_by_turn.setdefault(e["turn"], []).append(e)

    print(f"# Glider Voice Session Analysis — {session_dir.name}")
    print(f"Directory: {session_dir}")
    print(
        f"Version: {start.get('app_version', '?')} · Mode: {start.get('mode', '?')} · "
        f"Auto-finish: {start.get('auto_finish')} · Prime vision: {start.get('prime_vision')} · "
        f"Start with Terra: {start.get('prefer_detail')}"
    )
    if "perm_mic" in start:
        print(
            f"Permissions at start: AX={start.get('perm_ax')} · Screen={start.get('perm_screen')} · Mic={start.get('perm_mic')}"
        )
    if end:
        print(f"Recorded duration: {end.get('duration_s', 0):.1f} s · Logged turns: {len(turns)}")
    else:
        print(f"Logged turns: {len(turns)} (session still open or stopped abruptly)")
    print()

    if diagnostics:
        print("## Session Diagnostics")
        for d in diagnostics:
            extra = {k: v for k, v in d.items() if k not in ("type", "event", "at", "session_ms")}
            print(f"- +{d.get('session_ms', 0):.0f} ms · {d.get('event')} {extra if extra else ''}".rstrip())
        print()

    if not turns:
        print("No completed turns recorded yet.")
        return

    voice_turns = [t for t in turns if t.get("source") in ("dictate", "live_voice")]
    verified = [t for t in turns if t.get("completed_steps", 0) > 0 and not t.get("cancelled")]
    cancelled = [t for t in turns if t.get("cancelled")]
    errored = [t for t in turns if t.get("error")]
    prep_hits = sum(1 for t in turns if t.get("used_preparation"))
    ocr_hits = sum(1 for t in turns if t.get("reused_ocr"))
    escalations = sum(1 for t in turns if t.get("escalated_to_terra"))
    self_corrections = sum(1 for t in turns if t.get("self_corrected"))
    known_costs = [t["estimated_usd"] for t in turns if isinstance(t.get("estimated_usd"), (int, float))]
    unknown_cost_turns = sum(1 for t in turns if t.get("estimated_usd") is None)

    print("## Summary")
    print(f"- Total turns: {len(turns)} ({len(voice_turns)} voice, {len(turns) - len(voice_turns)} typed)")
    print(f"- Verified action turns: {len(verified)}/{len(turns)} · Cancelled/interrupted: {len(cancelled)} · Errors: {len(errored)}")
    print(
        f"- Speculative prep hits: {prep_hits} · OCR cache reuses: {ocr_hits} · "
        f"Mid-sentence self-corrections: {self_corrections} · Luna→Terra escalations: {escalations}"
    )
    cost_note = f" (+{unknown_cost_turns} unknown-cost turns)" if unknown_cost_turns else ""
    print(f"- Estimated API cost: ${sum(known_costs):.6f}{cost_note}")
    print()

    print("## Latency Breakdown")
    asr_lag = [t["speech_end_to_submit_ms"] for t in voice_turns if t.get("speech_end_to_submit_ms") is not None]
    sub_disp = [t["submit_to_dispatch_ms"] for t in turns if t.get("submit_to_dispatch_ms") is not None]
    e2e_disp = [t["speech_end_to_dispatch_ms"] for t in voice_turns if t.get("speech_end_to_dispatch_ms") is not None]
    e2e_done = [t["speech_end_to_end_ms"] for t in voice_turns if t.get("speech_end_to_end_ms") is not None]
    sub_done = [t["submit_to_end_ms"] for t in turns if t.get("submit_to_end_ms") is not None]
    first_audio = [t["first_reply_audio_ms"] for t in voice_turns if t.get("first_reply_audio_ms") is not None]
    print(f"- Speech end → final transcript (ASR lag): {fmt_stats(asr_lag)}")
    print(f"- Submit → first dispatch (Glider local/cloud): {fmt_stats(sub_disp)}")
    print(f"- Speech end → first dispatch (voice-to-action): {fmt_stats(e2e_disp)}")
    print(f"- Speech end → turn complete: {fmt_stats(e2e_done)}")
    print(f"- Submit → turn complete (all turns): {fmt_stats(sub_done)}")
    if first_audio:
        print(f"- Speech end → first Live voice audio: {fmt_stats(first_audio)}")
    print()

    route_counts = Counter()
    for t in turns:
        rs = t.get("routes") or ["none"]
        route_counts[" -> ".join(rs)] += 1
    print("## Routing Mix")
    for route, count in route_counts.most_common():
        print(f"- {route}: {count}")
    print()

    print("## Per-Turn Detail")
    print("| # | Source | App | Command | Audio | Routes | ASR ms | E2E dispatch ms | Total ms | Prep | Cost | Outcome |")
    print("|---:|---|---|---|---:|---|---:|---:|---:|---|---:|---|")
    audio_warnings = []
    for t in turns:
        tid = t.get("turn")
        audio_file = t.get("audio_file") or ""
        audio_info = inspect_wav(session_dir / audio_file) if audio_file else None
        if audio_info and not audio_info.get("error"):
            audio_cell = f"{audio_info['duration_s']:.1f}s ({audio_info['rms_dbfs']} dB)"
            if audio_info["rms_dbfs"] is not None and audio_info["rms_dbfs"] < -45:
                audio_warnings.append(f"Turn {tid} ({audio_file}): very quiet audio ({audio_info['rms_dbfs']} dBFS)")
            elif audio_info["peak"] >= 0.99:
                audio_warnings.append(f"Turn {tid} ({audio_file}): clipped mic signal (peak {audio_info['peak']})")
        elif audio_file:
            audio_cell = "missing"
            audio_warnings.append(f"Turn {tid}: missing audio file {audio_file}")
        else:
            audio_cell = "—"
        asr = f"{t['speech_end_to_submit_ms']:.0f}" if t.get("speech_end_to_submit_ms") is not None else "—"
        e2e = f"{t['speech_end_to_dispatch_ms']:.0f}" if t.get("speech_end_to_dispatch_ms") is not None else "—"
        tot = f"{t['submit_to_end_ms']:.0f}" if t.get("submit_to_end_ms") is not None else "—"
        prep = "OCR" if t.get("reused_ocr") else ("AX" if t.get("used_preparation") else ("SC" if t.get("self_corrected") else "—"))
        usd = f"${t['estimated_usd']:.5f}" if isinstance(t.get("estimated_usd"), (int, float)) else t.get("cost_label", "?")
        routes = "→".join(t.get("routes") or ["—"])
        cmd = (t.get("command") or "").replace("|", "\\|")[:45]
        out = (t.get("outcome") or "").replace("|", "\\|")[:50]
        app = (t.get("focus_bundle") or "").split(".")[-1]
        print(f"| {tid} | {t.get('source')} | {app} | {cmd} | {audio_cell} | {routes} | {asr} | {e2e} | {tot} | {prep} | {usd} | {out} |")

    if audio_warnings:
        print("\n## Audio Warnings")
        for w in audio_warnings:
            print(f"- {w}")

    slow = [
        t for t in turns
        if (t.get("speech_end_to_dispatch_ms") or t.get("submit_to_dispatch_ms") or 0) > 500
    ]
    if slow:
        print("\n## Slow / High-Latency Turns (>500 ms to dispatch)")
        for t in slow:
            ps = partials_by_turn.get(t["turn"], [])
            print(
                f"- Turn {t['turn']}: “{t.get('command')}” | routes={t.get('routes')} | "
                f"ASR={t.get('speech_end_to_submit_ms')} ms | milestones={t.get('milestones_ms')} | partials={len(ps)}"
            )


if __name__ == "__main__":
    main()
