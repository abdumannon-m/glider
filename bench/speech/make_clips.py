"""Make the spoken test clips for Experiment 1 (hear-to-act latency).

Each clip is a 16 kHz mono 16-bit WAV made with macOS `say`, so the exact moment
speech ends is known from the samples. The manifest records that moment
(`speech_end_s`), which is the clock start for "end of speech -> first correct
action". You can replace any clip with your own recording of the same words:
re-run with --measure-only to recompute the speech end from the WAV files.

Usage:
  python bench/speech/make_clips.py            # make clips + manifest
  python bench/speech/make_clips.py --measure-only
"""
import argparse
import array
import json
import os
import subprocess
import sys
import wave

HERE = os.path.dirname(os.path.abspath(__file__))
CLIPS = os.path.join(HERE, "clips")
LABELS = ["Preview mode", "Preview limits", "Show annotations", "Show annotation count"]
FRAME_S = 0.010


def speech_bounds(samples, rate, floor=0.004):
    """Return (start_s, end_s) of speech, or None if the clip is silent.

    Frames are 10 ms. A frame is speech when its RMS (on a -1..1 scale) is above
    max(floor, 4 x the quietest-decile RMS), so steady room noise in a real
    recording does not count as speech. The end is the end of the last speech
    frame, so trailing silence never counts.
    """
    n = max(1, int(rate * FRAME_S))
    rms = []
    for i in range(0, len(samples) - n + 1, n):
        chunk = samples[i:i + n]
        rms.append((sum(s * s for s in chunk) / n) ** 0.5 / 32768.0)
    if not rms:
        return None
    quiet = sorted(rms)[: max(1, len(rms) // 10)]
    threshold = max(floor, 4 * (sum(quiet) / len(quiet)))
    loud = [i for i, r in enumerate(rms) if r > threshold]
    if not loud:
        return None
    return loud[0] * FRAME_S, (loud[-1] + 1) * FRAME_S


def read_wav(path):
    with wave.open(path, "rb") as w:
        if w.getsampwidth() != 2 or w.getnchannels() != 1:
            raise ValueError(f"{path}: need 16-bit mono WAV")
        data = array.array("h", w.readframes(w.getnframes()))
        if sys.byteorder == "big":
            data.byteswap()
        return data, w.getframerate()


def clip_specs():
    """30 requests against the benchmark fixture's four look-alike checkboxes."""
    specs = []
    phrasings = [("Turn {v} {l}", None), ("Please turn {v} {l}", "Daniel"),
                 ("{e} {l}", None)]
    for li, label in enumerate(LABELS):
        for want in ("on", "off"):
            for pi, (pattern, voice) in enumerate(phrasings):
                verb = "Enable" if want == "on" else "Disable"
                text = pattern.format(v=want, l=label, e=verb)
                specs.append(dict(id=f"plain-{li}-{want}-{pi}", kind="plain", say=text,
                                  words=text, target=label, want=want, voice=voice))
    # Mid-sentence pauses: a pause longer than the 0.6 s quiet wait may end the turn early.
    for i, (ms, label, want) in enumerate([(450, "Preview limits", "on"),
                                            (700, "Show annotations", "off"),
                                            (900, "Show annotation count", "on")]):
        specs.append(dict(id=f"pause-{i}", kind="pause",
                          say=f"Turn {want} [[slnc {ms}]] {label}",
                          words=f"Turn {want} ... {label}", target=label, want=want,
                          voice=None, pause_ms=ms))
    # Self-corrections: acting on the first label is a wrong action.
    for i, (wrong, label, want) in enumerate([("Preview limits", "Preview mode", "on"),
                                               ("Show annotations", "Show annotation count", "off"),
                                               ("Preview mode", "Preview limits", "off")]):
        specs.append(dict(id=f"correct-{i}", kind="correction",
                          say=f"Turn {want} {wrong} [[slnc 300]] no, {label}",
                          words=f"Turn {want} {wrong}... no, {label}", target=label,
                          want=want, voice=None, decoy=wrong))
    return specs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--measure-only", action="store_true",
                    help="keep existing WAVs (e.g. your own recordings), recompute speech ends")
    args = ap.parse_args()
    os.makedirs(CLIPS, exist_ok=True)
    out = []
    for spec in clip_specs():
        path = os.path.join(CLIPS, spec["id"] + ".wav")
        if not args.measure_only:
            cmd = ["say", "--file-format=WAVE", "--data-format=LEI16@16000", "-o", path]
            if spec["voice"]:
                cmd += ["-v", spec["voice"]]
            subprocess.run(cmd + [spec["say"]], check=True)
        samples, rate = read_wav(path)
        bounds = speech_bounds(samples, rate)
        if bounds is None:
            sys.exit(f"{path}: no speech found")
        entry = {k: v for k, v in spec.items() if k not in ("say", "voice")}
        entry.update(wav=os.path.relpath(path, HERE), rate=rate,
                     duration_s=round(len(samples) / rate, 3),
                     speech_start_s=round(bounds[0], 3), speech_end_s=round(bounds[1], 3))
        out.append(entry)
    with open(os.path.join(HERE, "manifest.json"), "w") as f:
        json.dump(out, f, indent=1)
    kinds = {}
    for e in out:
        kinds[e["kind"]] = kinds.get(e["kind"], 0) + 1
    print(f"{len(out)} clips ({', '.join(f'{v} {k}' for k, v in kinds.items())}) -> bench/speech/manifest.json")


if __name__ == "__main__":
    main()
