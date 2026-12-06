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


def check_walk_key() -> list[str]:
    """The walk key must exist, be bound, and actually change the speed.

    The round before this one proved walking was *possible* - the speed is
    eased, so the walk clip shows on the way up to a run. That is not the same
    as being able to walk, and it was not enough: a player with no walk key
    still has exactly one speed to choose, and the walk clip flashes past in a
    quarter second at the start of every press.

    So this asserts the pace is choosable, and - the part that actually broke
    the look - that the two presentation numbers that USED to be divided by the
    authored full pace are not any more. Lean and cadence scaled by 0.45 is a
    slowed-down run; a walk has to be its own clip at its own rate.
    """
    text = PLAYER.read_text()
    problems: list[str] = []

    if "key" not in text or "walk_speed_scale" not in text:
        problems.append("player.gd: no walk_speed_scale - there is no pace to "
                        "choose, only the run")
        return problems

    held = re.search(r"func _walk_held\(\) -> bool:[\s\S]*?\n\n\n", text)
    if held is None:
        problems.append("player.gd: no _walk_held() - the walk key has no reader")
    elif 'pressed("walk"' not in held.group(0):
        problems.append(
            'player.gd: _walk_held() does not read the "walk" action, so the '
            'key is registered and never consulted')

    # It has to be applied, and applied before the target speed is computed.
    applies = re.search(r"if _walk_held\(\):\n\t+\t*speed \*= walk_speed_scale",
                        text)
    if applies is None:
        problems.append("player.gd: walk_speed_scale is never applied to the "
                        "speed - holding the key would do nothing")

    # The gate that reads bindings owns the "one key, one action" rule; what
    # matters here is that `walk` is registered at all.
    main_text = (ROOT / "scripts" / "main.gd").read_text()
    if not re.search(r'_add_key_action\(\s*"walk"', main_text):
        problems.append("main.gd: the walk action is never registered, so the "
                        "key the HUD advertises does nothing")

    # --- the look: the walk must not be a scaled-down run -----------------
    gait = re.search(r"func _update_gait\([\s\S]*?\n\n\n", text)
    if gait is None:
        problems.append("player.gd: cannot find _update_gait()")
    else:
        # Only the branch that runs when a run clip EXISTS (i.e. the real case).
        # The fallback branch below it has no run art to play and legitimately
        # scales a stride bob by the authored pace.
        body = gait.group(0).split("var gait_weight")[0]
        if "planar_speed / move_speed" in body:
            problems.append(
                "player.gd: _update_gait still divides the pace by the authored "
                "full `move_speed`. At walking speed that is 0.45, so the lean "
                "is half-strength and the cycle runs at 45% of its authored "
                "rate - a slowed-down run, which is what 'always running' "
                "looks like")
    if "var wanted: float = 1.0" not in text:
        problems.append(
            "player.gd: the walk/run cadence is not pinned to the clip's own "
            "rate - a walk sheet played slowly is not a walk")

    # --- the gait must read the steered pace, not last frame's slide ------
    if "_steer_speed" not in text:
        problems.append(
            "player.gd: the animation reads the measured speed, so the clip "
            "lags the input by a frame and a walk key cannot agree with the "
            "clip that is playing")
    elif not re.search(r"var planar_speed: float = _steer_speed", text):
        problems.append("player.gd: _steer_speed is tracked but the animation "
                        "does not read it")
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

    pace = check_walk_key()
    for problem in pace:
        print(f"check_jump: FAIL - {problem}")
    if pace:
        return 1
    print("check_jump: the walk key exists, is bound, changes the speed, and "
          "the walk is its own clip at its own rate")
    return 0


if __name__ == "__main__":
    sys.exit(main())
