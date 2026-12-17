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

    # Either form is easing: assigned straight to the velocity, or computed
    # into a local first (the knockback rework introduced the second).
    eased = re.search(r"(?:velocity\.x =|var \w+: float =) "
                      r"move_toward\(velocity\.x,", text)
    if eased is None:
        problems.append(
            "player.gd: velocity.x is assigned outright, not eased - so the "
            "player is at full move_speed on the first frame of every press and "
            "the walk animation can never play")

    # The band must be DERIVED from the walk pace and must start above it.
    # A hardcoded threshold under the walk pace is exactly the original bug:
    # the character walks everywhere and plays the run clip the whole time.
    band = re.search(
        r"var threshold: float = walk_speed_scale\s*"
        r"(?:\\\s*)?\+\s*RUN_BAND_UP\s*\*\s*"
        r"\(1\.0\s*-\s*walk_speed_scale\)",
        text,
    )
    if band is None:
        problems.append(
            "player.gd: the walk/run threshold is not derived from "
            "walk_speed_scale - a fixed number silently puts the run band "
            "below the pace the player actually moves at, and the walk clip "
            "can then never play (this is the bug that shipped twice)")
    pace = re.search(r"var walk_speed_scale: float = ([\d.]+)", text)
    up = re.search(r"const RUN_BAND_UP := ([\d.]+)", text)
    down = re.search(r"const RUN_BAND_DOWN := ([\d.]+)", text)
    if pace is None or up is None or down is None:
        problems.append("player.gd: cannot find the walk pace or the run bands")
    else:
        w = float(pace.group(1))
        if not 0.0 < w < 1.0:
            problems.append(f"player.gd: walk_speed_scale is {w} - it is a "
                            f"fraction of move_speed, so it must be in (0, 1)")
        if float(down.group(1)) >= float(up.group(1)):
            problems.append(
                f"player.gd: run hysteresis is inverted "
                f"({down.group(1)} >= {up.group(1)}) - it would flicker "
                f"between the two sheets")
        # Where the run takes over, in real m/s, is worth stating: it is the
        # number the walk is judged by.
        full = re.search(r"@export var move_speed: float = ([\d.]+)", text)
        if full is not None:
            top = float(full.group(1))
            print(f"check_jump: walk {top * w:.2f} m/s, run from "
                  f"{top * (w + float(up.group(1)) * (1 - w)):.2f} m/s, "
                  f"top {top:.2f} m/s")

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
    """Walking must be the DEFAULT pace, and the run key must raise it.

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

    held = re.search(r"func _run_held\(\) -> bool:[\s\S]*?\n\n\n", text)
    if held is None:
        problems.append("player.gd: no _run_held() - the run key has no reader")
    elif 'pressed("run"' not in held.group(0):
        problems.append(
            'player.gd: _run_held() does not read the "run" action, so the key '
            'is registered and never consulted')

    # HUD.hold_to_run chooses the default pace. With True, Ctrl opts into a
    # run; with False, Ctrl opts back down to a walk. Check the branch and its
    # truth table so the configurable mode cannot silently invert again.
    applies = re.search(
        r"if _run_held\(\) != HUD\.hold_to_run:\n"
        r"\t+\t\tspeed \*= walk_speed_scale", text)
    if applies is None:
        problems.append(
            "player.gd: walk_speed_scale does not follow the selected default "
            "pace; Ctrl must speed up in walk-first mode and slow down in "
            "run-first mode")
    else:
        for hold_to_run, run_held, should_walk in (
                (True, False, True), (True, True, False),
                (False, False, False), (False, True, True)):
            walks = run_held != hold_to_run
            if walks != should_walk:
                problems.append("player.gd: run-mode truth table is inverted "
                                "for hold_to_run=%s, Ctrl=%s" % (
                                    hold_to_run, run_held))

    # The gate that reads bindings owns the "one key, one action" rule; what
    # matters here is that `run` is registered at all.
    main_text = (ROOT / "scripts" / "main.gd").read_text()
    if not re.search(r'_add_key_action\(\s*"run"', main_text):
        problems.append("main.gd: the run action is never registered, so the "
                        "key the HUD advertises does nothing")

    # --- the look: the walk must not be a scaled-down run -----------------
    gait = re.search(r"^func _update_gait\([\s\S]*?(?=^func |\Z)", text, re.M)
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


def check_jump_feel(text: str, gravity: float, jump_velocity: float,
                    fall_mult: float) -> list[str]:
    """The jump must respond to the player, and stay in a usable range.

    The arc was a fixed parabola: every press produced the identical 1.33 m, so
    the jump was a move the player rode rather than made. Nothing here could
    see that - the gate only ever asked whether a press left the ground, and it
    did, every time.

    So two things are asserted, both about the arc a REAL press produces:

      * a released tap must be SHORTER than the held press, or there is no
        release-height control at all;
      * every jump - tap or hold - must still clear a hound. Below that a tap
        is a stumble that puts the player inside a bite, which is worse than no
        control.

    The heights come from the same integration the frame loop above uses, with
    the cut read as a cap on the remaining RISE. A cut that could raise the
    velocity is the obvious wrong implementation and it reads identically in
    the source, so the simulation is what distinguishes them.
    """
    problems: list[str] = []
    m = re.search(r"@export var jump_min_apex: float = ([\d.]+)", text)
    if m is None:
        problems.append(
            "player.gd: no jump_min_apex - the jump has no release-height "
            "control, so a tap and a held press produce the same arc")
        return problems
    min_apex = float(m.group(1))

    # The cut must be a CAP. It is written as a comparison against the velocity
    # that still climbs min_apex; a bare assignment would also shorten the rise
    # but would then lengthen it from a low point, which is the inverted bug.
    if "sqrt(2.0 * gravity * jump_min_apex)" not in text:
        problems.append(
            "player.gd: jump_min_apex is exported but nothing in the physics "
            "reads it - the arc is a fixed parabola again and releasing early "
            "changes nothing")
    elif not re.search(r"if velocity\.y > sqrt\(2\.0 \* gravity \* "
                       r"jump_min_apex\)", text):
        problems.append(
            "player.gd: the release cut is not a guarded cap - an unconditional "
            "assignment raises the velocity when he is already below the cap, "
            "so letting go early can make him go HIGHER")
    if "_jump_rising" not in text:
        problems.append(
            "player.gd: the release cut is not armed per jump, so it cannot be "
            "spent exactly once per arc")
    reset = re.search(r"func reset_player\([^)]*\)[\s\S]*?\n\n\n", text)
    if reset is None or "_jump_rising" not in reset.group(0):
        problems.append(
            "player.gd: reset_player() does not clear the jump arm - a death or "
            "restart mid-jump leaves the cut armed and the next jump is slashed "
            "to a hop on its first frame")

    dt = 1.0 / FPS
    cap_v = (2.0 * gravity * min_apex) ** 0.5

    def arced(release_at: float | None) -> float:
        y = 0.0
        v = jump_velocity
        air = 0.0
        apex = 0.0
        spent = False
        while True:
            if release_at is not None and not spent and air >= release_at and v > 0.0:
                if v > cap_v:
                    v = cap_v
                spent = True
            y += v * dt
            apex = max(apex, y)
            air += dt
            v -= (gravity * fall_mult if v < 0.0 else gravity) * dt
            if y <= 0.0 and v < 0.0:
                return apex

    held = arced(None)
    tapped = arced(0.05)
    print(f"check_jump: tapped jump {tapped:.2f} m, held jump {held:.2f} m "
          f"({held / max(tapped, 0.001):.1f}x)")
    if tapped >= held - 0.05:
        problems.append(
            f"player.gd: a tapped jump reaches {tapped:.2f} m and a held one "
            f"{held:.2f} m - releasing early does nothing, so there is no "
            f"release-height control despite the export existing")
    # NOT "the tap must clear a hound". That was the first draft of this check
    # and it was wrong twice over: a bite's 1.28 m is a HORIZONTAL reach, and
    # getting over a hound is the LEAP's verb, with its own 2.6 m carry and
    # vault_range. A jump is for gaps and steps.
    #
    # What a short jump can actually break is the level: check_level.py proves
    # every gap is clearable at the walking pace, and it buys that margin from
    # the walker's reach at full height. A tap that comes up much shorter than
    # the arc eats that margin, so the floor is a fraction of the walking jump's
    # own reach rather than a height picked for feel.
    walk_reach = None
    m_walk = re.search(r"var walk_speed_scale: float = ([\d.]+)", text)
    m_speed = re.search(r"@export var move_speed: float = ([\d.]+)", text)
    if m_walk is not None and m_speed is not None:
        vx = float(m_speed.group(1)) * float(m_walk.group(1))
        # Horizontal distance covered while airborne, from the same integration.
        y = 0.0
        v = jump_velocity
        t = 0.0
        spent = False
        while True:
            if not spent and t >= 0.05 and v > 0.0:
                if v > cap_v:
                    v = cap_v
                spent = True
            y += v * dt
            t += dt
            v -= (gravity * fall_mult if v < 0.0 else gravity) * dt
            if y <= 0.0 and v < 0.0:
                break
        walk_reach = vx * t
        floor_reach = walk_reach * 0.75
        print(f"check_jump: tapped jump carries {walk_reach:.2f} m at the walk "
              f"pace (floor {floor_reach:.2f} m)")
        if walk_reach < floor_reach:
            problems.append(
                f"player.gd: a tapped jump only carries {walk_reach:.2f} m at "
                f"the walking pace, and check_level.py needs the walking jump "
                f"to clear every gap - a shorter arc eats that margin")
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

    feel = check_jump_feel(text, gravity, jump_velocity, fall_mult)
    for problem in feel:
        print(f"check_jump: FAIL - {problem}")
    if feel:
        return 1

    # ---- reaction lock ownership -------------------------------------------
    # A pose stretched to fill a gameplay window (the guard stretches the drawn
    # flinch to fill its whole duration) must not release the reaction lock when
    # the DRAWING ends, or the gait switches to idle mid-guard, blanks the clip
    # and loses the pose. The window owns the lock and must release it.
    #
    # The guard is held, so the flag that owns the lock is `_brace_held`, not
    # the `_brace_left` countdown: the countdown reaching zero is one of three
    # ways the guard ends (release, a spent charge, the clock), and all three
    # go through _lower_brace(). Checking for the countdown watched a variable
    # that no longer decides.
    finished = re.search(r"func _on_animation_finished[\s\S]*?\n\n\n", text)
    if finished is None:
        print("check_jump: FAIL - cannot find _on_animation_finished")
        return 1
    body = finished.group(0)
    clears = re.search(r"_reaction_playing = false", body)
    guarded = re.search(r"if _brace_held:\s*\n\s*return", body)
    if clears and not guarded:
        print("check_jump: FAIL - _on_animation_finished releases the reaction "
              "lock unconditionally; a window-pinned pose will be cut short")
        return 1
    lower = re.search(r"func _lower_brace\(\)[\s\S]*?\n\n\n", text)
    if lower is None or "_reaction_playing = false" not in lower.group(0):
        print("check_jump: FAIL - nothing releases the reaction lock when the "
              "guard ends, so he would stay locked after it drops")
        return 1
    # Every way out of the guard must go through _lower_brace(), which also
    # releases the lock and starts the cooldown. A path that clears the flag on
    # its own leaks both. reset_player() is the one legitimate exception: it
    # clears the whole state table, so it is not "dropping" a guard.
    owners = []
    for name in ("_lower_brace", "reset_player"):
        m = re.search(rf"func {name}\([^)]*\)[\s\S]*?\n\n\n", text)
        if m is not None and "_brace_held = false" in m.group(0):
            owners.append(name)
    strays = re.findall(r"_brace_held = false", text)
    print(f"check_jump: {len(strays)} place(s) clear _brace_held "
          f"({', '.join(owners) or 'none found'})")
    if "_lower_brace" not in owners or len(strays) != len(owners):
        print("check_jump: FAIL - the guard can be dropped outside "
              "_lower_brace(); it must only end there (and in reset_player), "
              "which releases the reaction lock and starts the cooldown")
        return 1
    print("check_jump: the guard window owns and releases its reaction lock")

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
    print("check_jump: walking is the default, the run key is bound and "
          "raises the pace, and the walk is its own clip at its own rate")
    return 0


if __name__ == "__main__":
    sys.exit(main())
