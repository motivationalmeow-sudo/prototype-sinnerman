#!/usr/bin/env python3
"""Simulate the jump, frame by frame, using player.gd's own order of operations.

Every other gate here checks *static* facts: paths exist, gaps are jumpable,
members are real. None of them can see a logic bug, and one shipped: the jump
set `velocity.y = jump_velocity` and then, later in the same function, the
"stand on the floor" branch overwrote it with the -0.1 floor bias. `is_on_floor()`
is a cached result from the previous `move_and_slide`, so it still reports true
on the frame he jumps.

The symptom was exactly what the player reported: the jump animation played,
but he never left the ground.

This runs the real constants from player.gd through the real branching order,
so a regression of that class fails here instead of in the editor.

    python3 tools/check_jump.py

Exit code 1 if a jump press fails to produce a jump.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLAYER = ROOT / "scripts" / "player.gd"

FPS = 60.0


def number(text: str, name: str, kind: str = "float") -> float:
    m = re.search(rf"@export var {name}: {kind} = ([\d.]+)", text)
    if not m:
        raise SystemExit(f"check_jump: cannot find {name} in player.gd")
    return float(m.group(1))


def check_walk_band() -> list[str]:
    """The walk clip must be reachable by ordinary movement.

    The player is at 100% of move_speed the instant a key goes down unless the
    speed is eased, so `_movement_anim`'s ratio is always 1.0 and the run sheet
    wins every frame. That shipped: the walk animation was imported, drawn and
    loaded, and could never play. Nothing errored and nothing looked broken -
    there was simply no such thing as moving slowly.

    So two things are asserted: the speed is EASED toward the target rather
    than assigned, and the run band starts above the walk band with something
    left in the middle.
    """
    text = PLAYER.read_text()
    problems: list[str] = []

    eased = re.search(r"velocity\.x = move_toward\(velocity\.x,", text)
    if eased is None:
        problems.append(
            "player.gd: velocity.x is assigned outright, not eased - so the "
            "player is at full move_speed on the first frame of every press and "
            "the walk animation can never play")

    band = re.search(r"var threshold: float = ([\d.]+)\n"
                     r"\tif _current_anim == _run_anim:\n"
                     r"\t\tthreshold = ([\d.]+)", text)
    if band is None:
        problems.append("player.gd: cannot find the walk/run threshold")
    else:
        up, down = float(band.group(1)), float(band.group(2))
        if up <= 0.6:
            problems.append(
                f"player.gd: the run band starts at {up:.2f} of top speed, "
                f"which leaves almost nothing to walk at")
        if down >= up:
            problems.append(
                f"player.gd: run hysteresis is inverted ({down:.2f} >= "
                f"{up:.2f}) - it would flicker between the two sheets")

    # Analog input: a digital read flattens a stick to 0 or 1.
    keys = ROOT / "scripts" / "key_bindings.gd"
    if keys.exists():
        kcode = keys.read_text()
        if "get_action_strength" not in kcode:
            problems.append(
                "key_bindings.gd: horizontal() uses a digital read, so an "
                "analog stick cannot ask for less than full speed - which is "
                "the other half of not being able to walk")
    else:
        problems.append("scripts/key_bindings.gd is missing")
    return problems


def main() -> int:
    text = PLAYER.read_text()
    gravity = number(text, "gravity")
    jump_velocity = number(text, "jump_velocity")
    max_fall = number(text, "max_fall_speed")
    fall_mult = number(text, "fall_gravity_multiplier")
    coyote = number(text, "coyote_time")
    buffer_time = number(text, "jump_buffer_time")

    # Standing on the floor: the cached is_on_floor() is true, coyote is full
    # and a jump press has just been buffered.
    on_floor = True
    coyote_left = coyote
    buffer_left = buffer_time
    velocity_y = -0.1  # the floor bias from the previous frame
    pos_y = 0.0
    dt = 1.0 / FPS

    # The guard as the script actually writes it. Reading it (rather than
    # assuming the fixed form) is the whole point: a gate that hardcodes the
    # correct branch cannot detect the incorrect one.
    # Two comment lines sit between the condition and the assignment.
    m = re.search(r"if is_on_floor\(\)([^:\n]*):\n(?:\s*#[^\n]*\n)*\s*"
                  r"velocity\.y = -0\.1", text)
    if not m:
        raise SystemExit("check_jump: cannot find the floor-bias branch in player.gd")
    guard = m.group(1).strip()
    skip_when_jumped = "jumped_now" in guard
    shown = ("if is_on_floor() and not jumped_now:" if "jumped_now" in guard
             else "if is_on_floor():")
    print(f"check_jump: floor bias guard is `{shown}`")

    # ---- one frame of _apply_vertical_physics, in the script's own order ----
    if on_floor:
        coyote_left = coyote
    jumped_now = False
    if buffer_left > 0.0 and coyote_left > 0.0:
        velocity_y = jump_velocity          # _do_jump()
        buffer_left = 0.0
        coyote_left = 0.0
        jumped_now = True

    # The guard that was missing. Without `and not jumped_now` this branch
    # overwrites the jump in the same frame, because `on_floor` is stale.
    if on_floor and (skip_when_jumped is False or not jumped_now):
        velocity_y = -0.1
    else:
        g = gravity * fall_mult if velocity_y < 0.0 else gravity
        velocity_y = max(velocity_y - g * dt, -max_fall)

    apex = 0.0
    if not jumped_now:
        print("check_jump: FAIL - the jump press produced no upward velocity")
        print(f"  velocity.y after the frame is {velocity_y:+.2f}, expected "
              f"+{jump_velocity:.2f}")
        print("  the floor branch is overwriting the jump; is_on_floor() is a "
              "cached result from the previous move_and_slide")
        return 1

    # ---- follow the arc to its apex, to sanity-check the numbers ----
    while velocity_y > 0.0:
        pos_y += velocity_y * dt
        apex = max(apex, pos_y)
        g = gravity * fall_mult if velocity_y < 0.0 else gravity
        velocity_y = velocity_y - g * dt

    expected = jump_velocity * jump_velocity / (2.0 * gravity)
    print(f"check_jump: jump velocity +{jump_velocity:.2f} m/s survives the frame")
    print(f"  apex {apex:.2f} m (formula {expected:.2f} m)")
    if apex < 1.0:
        print("check_jump: FAIL - apex under 1 m, too low to clear the level")
        return 1
    print("check_jump: the jump actually leaves the ground")

    # ---- reaction lock ownership -------------------------------------------
    # A pose held on a gameplay window (brace pins a 0.29 s roll to a 0.6 s
    # guard) must not release the reaction lock when the drawing ends, or the
    # gait switches to idle mid-guard, blanks the clip and loses the pose.
    # Window timers (brace) must release it when the window itself ends.
    finished = re.search(r"func _on_animation_finished[\s\S]*?\n\n\n", text)
    if finished is None:
        print("check_jump: FAIL - cannot find _on_animation_finished")
        return 1
    body = finished.group(0)
    clears = re.search(r"_reaction_playing = false", body)
    guarded = re.search(r"if _brace_left > 0\.0:\s*\n\s*return", body)
    if clears and not guarded:
        print("check_jump: FAIL - _on_animation_finished releases the reaction "
              "lock unconditionally; a window-pinned pose will be cut short")
        return 1
    if not re.search(r"_brace_left <= 0\.0:[\s\S]{0,200}_reaction_playing = false",
                     text):
        print("check_jump: FAIL - the brace window never releases the reaction "
              "lock, so he would stay locked after the guard ends")
        return 1
    print("check_jump: the brace window owns and releases its reaction lock")

    band = check_walk_band()
    for problem in band:
        print(f"check_jump: FAIL - {problem}")
    if band:
        return 1
    print("check_jump: walking is reachable - speed is eased, and the run band "
          "starts above the walk band")
    return 0


if __name__ == "__main__":
    sys.exit(main())
