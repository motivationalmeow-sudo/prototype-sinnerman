#!/usr/bin/env python3
"""Check that a hound's bite staggers the player instead of launching him.

The bug this exists for was not a bad number. `knockback_strength` was 6.0,
which is a firm but reasonable shove, and nobody would look at it and flinch.
The problem was that the shove was ADDED to the velocity every frame:

    velocity.x = move_toward(velocity.x, wanted_speed, accel * delta) \\
        + _knockback.x

`move_toward` eases from the previous frame's velocity, and that velocity
already had the knockback baked into it. So each of the 0.14 s the shove lasted
added another 6 m/s on top of the last: one bite reached 20.8 m/s and slid him
11 m, through two rooms and out of an arena that had only just started.

So this gate models the bite rather than reading it. It replays the real
per-frame arithmetic at 60 Hz from the constants in player.gd, and fails if one
bite moves him further than a stagger has any business doing - or if it reaches
a speed above `knockback_strength`, which is the signature of accumulation.

    python3 tools/check_shove.py

Exit code 1 if a bite launches the player, or if the shove is added to the
velocity instead of replacing ground control for its duration.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLAYER = ROOT / "scripts" / "player.gd"

## One bite may not carry him further than this. A stagger that costs a third
## of a room is a cost; anything past a room is a teleport.
MAX_SHOVE_DISTANCE = 1.2
## How many frames the shove must be over in. Long enough to read, short
## enough that the player is never a passenger holding a key that does nothing.
MAX_SHOVE_SECONDS = 0.5

DT = 1.0 / 60.0


def numbers() -> dict[str, float]:
    text = PLAYER.read_text()
    out: dict[str, float] = {}
    for key in ("knockback_strength", "knockback_decay", "move_speed",
                "walk_speed_scale", "ground_acceleration"):
        m = re.search(rf"@?export var {key}: float = ([\d.]+)", text)
        if not m:
            raise SystemExit(f"check_shove: cannot find {key} in player.gd")
        out[key] = float(m.group(1))
    return out


def model_shove(p: dict[str, float], accumulate: bool) -> tuple[float, float, float]:
    """Displacement, peak speed and duration of one bite, per player.gd.

    `accumulate` decides which arithmetic is replayed, because the two forms
    are not "the same thing with a different constant" - they are different
    behaviours, and the gate has to be able to report the real number for the
    broken one. A model that hardcodes the fixed rule would print 0.65 m for
    code that actually launches him 11 m, which is a gate that lies.
    """
    kb: float = -p["knockback_strength"]
    vx: float = 0.0
    x: float = 0.0
    peak: float = 0.0
    seconds: float = 0.0
    wanted: float = p["move_speed"]  # running, into the hound, then released
    for i in range(240):
        if i > 0 and abs(kb) <= 0.05:
            break
        driven: float = vx + max(-p["ground_acceleration"] * DT,
                                 min(p["ground_acceleration"] * DT,
                                     wanted - vx))
        if accumulate:
            # The shipped form: eased from a velocity that already held the
            # shove, then the shove added again.
            vx = driven + kb
        elif abs(kb) > 0.05:
            vx = kb
        else:
            vx = driven
        x += vx * DT
        peak = max(peak, abs(vx))
        kb = min(0.0, kb + p["knockback_decay"] * DT)
        seconds += DT
    return abs(x), peak, seconds


def main() -> int:
    text = PLAYER.read_text()
    p = numbers()
    problems: list[str] = []

    # --- 1. the shove must not be summed into the velocity ---------------
    code = "\n".join(line.split("#", 1)[0] for line in text.split("\n"))
    accumulate = bool(re.search(
        r"velocity\.x = move_toward\(velocity\.x[^\n]*\n\s*\+ _knockback\.x",
        code))
    if accumulate:
        problems.append(
            "player.gd: the knockback is added to the velocity that move_toward "
            "eases from, so every frame of the shove adds it again - one bite "
            "reaches several times knockback_strength and carries him across "
            "rooms")
    if not re.search(r"velocity\.x = _knockback\.x if", code):
        problems.append(
            "player.gd: the shove does not replace ground control while it "
            "lasts, so the player keeps steering through a bite")

    # --- 2. and the modelled result has to be sane ------------------------
    distance, peak, seconds = model_shove(p, accumulate)
    print(f"check_shove: one bite at {p['knockback_strength']:.1f} m/s, "
          f"decaying {p['knockback_decay']:.0f} m/s^2")
    print(f"  moves him {distance:.2f} m over {seconds:.2f} s, "
          f"peak speed {peak:.2f} m/s")
    if distance > MAX_SHOVE_DISTANCE:
        problems.append(
            f"one bite carries him {distance:.2f} m, over the "
            f"{MAX_SHOVE_DISTANCE:.1f} m a stagger may cost")
    if peak > p["knockback_strength"] + 0.01:
        problems.append(
            f"one bite reaches {peak:.2f} m/s against a knockback_strength of "
            f"{p['knockback_strength']:.2f} - the shove is being amplified, "
            f"which means it is accumulating rather than being applied")
    if seconds > MAX_SHOVE_SECONDS:
        problems.append(
            f"the shove lasts {seconds:.2f} s, over the {MAX_SHOVE_SECONDS:.1f} s "
            f"a stagger may last - that is a period where the controls do "
            f"nothing")

    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_shove: a bite staggers him and stops - it does not launch him")
    return 0


if __name__ == "__main__":
    sys.exit(main())
