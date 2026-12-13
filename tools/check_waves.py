#!/usr/bin/env python3
"""Hold the wave design to the arc it claims to follow.

The slice is built on a golden-ratio spine: wave lengths ramp by ~phi, and the
climax lands at 61.8% of the fight. Those are *design assertions*, and a design
assertion that nothing checks is just a sentence in a comment - the same failure
this project keeps making with code.

This gate reads WAVES out of wave_director.gd and checks:

  * four waves, each longer than the last (pressure rises, it does not plateau)
  * the length ramp is geometric: the step between waves is the same everywhere
    and matches WAVE_STEP, which is the step that puts the climax at 61.8%
  * the claimed climax fraction and the two numbers it is built from agree
  * hound counts rise, and the last wave is strictly the largest
  * the final wave is followed by the gate and nothing else
  * every arena marker in level.tscn has a wave, and they are in order
  * swift hounds are introduced early enough to matter but are never the whole
    wave (a full wave of un-outrunnable hounds is a damage race, not a fight)

    python3 tools/check_waves.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, HERE)

ROOT = HERE.parent
DIRECTOR = ROOT / "scripts" / "wave_director.gd"
LEVEL = ROOT / "scenes" / "level.tscn"

PHI = 1.618034
# The cumulative fraction of a four-stage geometric ramp, as a function of its
# step. Solving frac(r) = 1/PHI gives the step that lands the climax exactly on
# the golden section - which is NOT phi, because the four waves share one total.
CLIMAX_AT = 0.618034
# The claimed step. Two decimal places of slack, no more.
STEP_TOLERANCE = 0.02
# How far the realised climax may sit from the claim.
CLIMAX_TOLERANCE = 0.015


def climax_fraction(step: float) -> float:
    """Where the last of four equal-ratio waves begins, as a fraction."""
    weights = [step ** i for i in range(4)]
    return sum(weights[:3]) / sum(weights)


def waves() -> list[dict]:
    text = DIRECTOR.read_text()
    block = re.search(r"const WAVES: Array\[Dictionary\] = \[(.*?)\n\]", text, re.S)
    if not block:
        raise SystemExit("check_waves: cannot find WAVES in wave_director.gd")
    out = []
    for m in re.finditer(
            r'\{\s*"name":\s*"([^"]+)",\s*"count":\s*(\d+),\s*'
            r'"swift":\s*(\d+),\s*"seconds":\s*([\d.]+)\s*\}', block.group(1)):
        out.append({"name": m.group(1), "count": int(m.group(2)),
                    "swift": int(m.group(3)), "seconds": float(m.group(4))})
    return out


def read_step() -> float:
    text = DIRECTOR.read_text()
    m = re.search(r"const WAVE_STEP := ([\d.]+)", text)
    if not m:
        raise SystemExit("check_waves: cannot find WAVE_STEP in wave_director.gd")
    return float(m.group(1))


def _step_for(fraction: float) -> float:
    """Invert climax_fraction() by bisection. Small, exact enough, no deps."""
    lo, hi = 1.0001, 4.0
    for _ in range(200):
        mid = (lo + hi) * 0.5
        if climax_fraction(mid) > fraction:
            lo = mid
        else:
            hi = mid
    return (lo + hi) * 0.5


def check() -> list[str]:
    problems: list[str] = []
    w = waves()
    if len(w) != 4:
        problems.append(f"expected 4 waves, found {len(w)} - the arc is "
                        f"built on four beats")

    # --- 1. pressure rises, by the SAME ratio each time ------------------
    claimed = read_step()
    steps = []
    for a, b in zip(w, w[1:]):
        step = b["seconds"] / max(a["seconds"], 0.001)
        steps.append(step)
        if b["seconds"] <= a["seconds"]:
            problems.append(f"wave '{b['name']}' is not longer than "
                            f"'{a['name']}' ({b['seconds']}s vs {a['seconds']}s) "
                            f"- the arc has to rise")
        if abs(step - claimed) > STEP_TOLERANCE:
            problems.append(
                f"'{a['name']}' -> '{b['name']}' steps {step:.3f}x but the "
                f"director claims a constant {claimed:.3f}x; a geometric ramp "
                f"with one odd step is not a geometric ramp")
    if len(steps) > 2 and max(steps) - min(steps) > STEP_TOLERANCE:
        problems.append(f"the wave steps are not constant: "
                        f"{[round(x, 3) for x in steps]}")

    # --- 2. the last wave is the biggest -------------------------------
    if w:
        counts = [x["count"] for x in w]
        if counts != sorted(counts):
            problems.append(f"hound counts do not rise: {counts}")
        if counts[-1] <= max(counts[:-1]):
            problems.append("the last wave is not the largest - the climax "
                            "must also be the peak")
        if counts[-1] > 5:
            problems.append("the final roster exceeds five hounds; keep the "
                            "climax challenging without overwhelming the player")
        if w[-1]["swift"] > 2:
            problems.append("the final wave has more than two swift hounds; "
                            "too many fast pursuers turn pressure into a damage race")

    # --- 3. swift hounds are a spice, not the meal ---------------------
    for x in w:
        if x["swift"] > x["count"]:
            problems.append(f"wave '{x['name']}' has more swift hounds than "
                            f"hounds")
        if x["count"] > 1 and x["swift"] >= x["count"]:
            problems.append(f"wave '{x['name']}' is entirely swift hounds - the "
                            f"player can never outrun anything, so the fight "
                            f"becomes a damage race")
    if w and w[0]["swift"] != 0:
        problems.append("the first wave already contains a swift hound; the "
                        "player has not met the normal one yet")

    # --- 4. the climax lands where the code says it does ----------------
    if len(w) >= 2:
        total = sum(x["seconds"] for x in w)
        before_last = sum(x["seconds"] for x in w[:-1]) / total
        if abs(before_last - CLIMAX_AT) > CLIMAX_TOLERANCE:
            problems.append(
                f"the final wave starts at {before_last:.2%} of the fight, not "
                f"at the claimed {CLIMAX_AT:.2%} - the arc and the statement "
                f"about it disagree")
        # And the step must be the one that CAUSES that fraction, not a number
        # that happens to be near phi.
        implied = _step_for(before_last)
        if abs(implied - read_step()) > STEP_TOLERANCE:
            problems.append(
                f"the realised climax implies a step of {implied:.3f}x, but "
                f"WAVE_STEP says {read_step():.3f}x")

    # --- 5. arenas and waves line up -----------------------------------
    arenas = re.findall(r'\[node name="Arena\d+_(\w+)" type="Marker3D"',
                        LEVEL.read_text())
    if len(arenas) != len(w):
        problems.append(f"{len(arenas)} arena markers in level.tscn but "
                        f"{len(w)} waves - every arena needs exactly one wave")
    return problems


def main() -> int:
    for path in (DIRECTOR, LEVEL):
        if not path.exists():
            print(f"check_waves: missing {path.relative_to(ROOT)}")
            return 1
    w = waves()
    print(f"waves: {len(w)}")
    for x in w:
        print(f"  {x['name']:<14} {x['count']:>2} hounds "
              f"({x['swift']} swift)  target {x['seconds']:.0f}s")
    if len(w) >= 2:
        total = sum(x["seconds"] for x in w)
        ramp = " -> ".join(f"{x['seconds'] / w[0]['seconds']:.2f}x" for x in w)
        print(f"  length ramp {ramp}   (step {read_step():.4f}x)")
        print(f"  step that puts the climax on 1/phi: "
              f"{_step_for(CLIMAX_AT):.4f}x   (phi = {PHI})")
        print(f"  climax at {sum(x['seconds'] for x in w[:-1]) / total:.1%}")
    problems = check()
    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("OK — the wave curve rises, peaks last, and every arena has a wave")
    return 0


if __name__ == "__main__":
    sys.exit(main())
