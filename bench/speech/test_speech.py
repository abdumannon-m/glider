"""Checks for the speech-end finder and the summary maths. Run: python bench/speech/test_speech.py"""
import array
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_clips import speech_bounds  # noqa: E402
from summarize import bootstrap_median_ci, median, p90, mcnemar_midp  # noqa: E402

RATE = 16000


def tone(seconds, amp):
    return [int(amp * 32767 * math.sin(2 * math.pi * 220 * i / RATE)) for i in range(int(seconds * RATE))]


def silence(seconds, noise=0):
    return [((i * 7919) % 11 - 5) * noise for i in range(int(seconds * RATE))]


def near(a, b, tol=0.011):
    return abs(a - b) <= tol


# Speech between 0.3 s and 1.1 s, digital silence around it.
s = array.array("h", silence(0.3) + tone(0.8, 0.3) + silence(0.7))
start, end = speech_bounds(s, RATE)
assert near(start, 0.3) and near(end, 1.1), (start, end)

# A mid-sentence pause must not move the end earlier.
s = array.array("h", tone(0.4, 0.3) + silence(0.9) + tone(0.3, 0.3) + silence(0.5))
assert near(speech_bounds(s, RATE)[1], 1.6)

# Steady room noise is not speech; quiet speech above it still is.
s = array.array("h", silence(0.5, noise=40) + tone(0.5, 0.05) + silence(0.5, noise=40))
start, end = speech_bounds(s, RATE)
assert near(start, 0.5) and near(end, 1.0), (start, end)

# Silence only.
assert speech_bounds(array.array("h", silence(1.0)), RATE) is None

# Summary maths.
assert median([3, 1, 2]) == 2 and median([1, 2, 3, 4]) == 2.5
assert p90(list(range(1, 11))) == 9.1
lo, hi = bootstrap_median_ci([100] * 20, seed=1)
assert lo == hi == 100
# McNemar mid-p: 0 vs 6 discordant pairs is significant, 0 vs 2 is not.
assert mcnemar_midp(0, 6) < 0.05 and mcnemar_midp(0, 2) > 0.05
assert mcnemar_midp(3, 3) == 1.0

print("Speech timing checks OK")
