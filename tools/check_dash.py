#!/usr/bin/env python3
"""Check the dash is worth its cooldown, and that the roll sheets go with moves.

Two things went wrong here, and they are the same thing seen from both ends.

**The dash was barely faster than the run.** 13.5 m/s for 0.18 s is 2.43 m;
a run covers 0.79 m in the same time, so the dash bought 1.6 m - and it costs
a 1.1 s cooldown. It read as a slide with i-frames rather than as a move.

**The roll was on the verb that cannot move.** `try_brace()` played the roll
sheet, and bracing touches velocity not at all - so the character rolled on
the spot, which is precisely what the player reported. Meanwhile the dash, the
verb with a sheet drawn for it, defaulted to the slide. One animation was spent
on the wrong verb and nobody noticed because both verbs are "the defensive one"
in conversation.

This gate holds the arithmetic and the pairing:

  1. The dash covers at least DASH_MIN_DISTANCE, and that is more than a run
     covers in the same time - a dash that a run could shadow is not a dash.
  2. It is at least DASH_RUN_RATIO times the running pace.
  3. No verb that cannot move plays a locomotion sheet: the brace may not use
     the roll or the slide.
  4. The dash's own style is a moving sheet (Slide or Roll), and the sheet it
     picks exists as a field.

    python3 tools/check_dash.py

Exit code 1 if the dash is a shuffle, or if a rooted verb steals a move's art.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLAYER = ROOT / "scripts" / "player.gd"
ENEMY = ROOT / "scripts" / "enemy.gd"

## Metres of ground the dash must buy. 3.0 m is a little over two of the
## level's widest gaps, so a dash can always be the answer to "that one is too
## far" - which is what a movement verb is for.
DASH_MIN_DISTANCE = 2.8
## The other failure: TOO powerful. Measured from the player's side, a dash is
## only as good as how often it comes back. At 1.1 s it returned before a
## hound's 1.4 s bite cycle finished, so no bite in the game was undodgeable
## and holding the key beat running (6.42 m/s sustained, 1.46x). A dodge must
## cost the player the chance to use it next time.
## Sustained pace may not exceed this multiple of a run.
DASH_SPAM_MAX_RATIO = 1.35
## The cooldown must be at least this fraction of the hound's bite cycle, so
## there is a bite you cannot roll through.
BITE_CYCLE_MARGIN = 1.15
## i-frames must be a fraction of the roll, not all of it: the roll is both the
## fastest movement and the dodge, and making them the same window means the
## safest moment is the one where he is already out of reach.
DASH_INVULN_MAX_SHARE = 0.75

## How many times the running pace the dash must be. Below this the eye reads
## it as running, not as a burst.
DASH_RUN_RATIO = 3.2
## Cleanup margin, so "just about equal" is still a fail.
EPS = 1e-6


def number(text: str, pattern: str, what: str) -> float:
    m = re.search(pattern, text)
    if m is None:
        raise SystemExit(f"check_dash: cannot find {what} in player.gd")
    return float(m.group(1))


def hound_number(name: str, what: str) -> float:
    """Read a tuning number off enemy.gd, so the two files cannot drift."""
    m = re.search(rf"@export var {name}: (?:float|int) = ([\d.]+)",
                  ENEMY.read_text())
    if m is None:
        raise SystemExit(f"check_dash: cannot find {what} in enemy.gd")
    return float(m.group(1))


def main() -> int:
    text = PLAYER.read_text()
    dash_speed = number(text, r"@export var dash_speed: float = ([\d.]+)",
                        "dash_speed")
    dash_duration = number(text, r"@export var dash_duration: float = ([\d.]+)",
                           "dash_duration")
    move_speed = number(text, r"@export var move_speed: float = ([\d.]+)",
                        "move_speed")
    dash_cooldown = number(
        text, r"@export var dash_cooldown: float = ([\d.]+)", "dash_cooldown")
    invuln = number(
        text, r"@export var dash_invuln_time: float = ([\d.]+)",
        "dash_invuln_time")
    style = re.search(r'@export_enum\("Slide", "Roll"\) var dash_style: int = (\d)',
                      text)

    problems: list[str] = []
    distance = dash_speed * dash_duration
    run_distance = move_speed * dash_duration
    ratio = dash_speed / move_speed
    print(f"check_dash: {dash_speed:g} m/s for {dash_duration:g}s = "
          f"{distance:.2f} m ({ratio:.2f}x the running pace); a run covers "
          f"{run_distance:.2f} m in the same time")

    # --- 1. it must cover ground, and more than a run -------------------
    if distance < DASH_MIN_DISTANCE:
        problems.append(
            f"the dash covers {distance:.2f} m, under the "
            f"{DASH_MIN_DISTANCE:.1f} m it needs to be worth a "
            f"{'cooldown' if 'dash_cooldown' in text else 'slot'}")
    if distance <= run_distance + EPS:
        problems.append(
            f"the dash covers {distance:.2f} m and a run covers "
            f"{run_distance:.2f} m in the same time - a run can shadow the "
            f"dash, so it is not a burst")
    # --- 2. it must read fast -------------------------------------------
    if ratio < DASH_RUN_RATIO:
        problems.append(
            f"the dash is {ratio:.2f}x the running pace (want "
            f"{DASH_RUN_RATIO:.1f}x); at that speed the eye reads it as "
            f"running, not as a burst")

    # --- 2b. and it must not be a free ticket ---------------------------------
    # Sustained pace while spamming: the dash, then running until the cooldown
    # clears, then dashing again. If that beats a run by much, the dash is not
    # a burst - it is just a faster way to travel, and the run key is dead.
    if dash_cooldown <= dash_duration:
        problems.append(
            f"the dash cooldown ({dash_cooldown:g}s) is no longer than the "
            f"dash ({dash_duration:g}s), so there is no wait between rolls")
    else:
        spam = (distance + (dash_cooldown - dash_duration) * move_speed) \
            / dash_cooldown
        spam_ratio = spam / move_speed
        print(f"check_dash: dashing, then running to the next roll, averages "
              f"{spam:.2f} m/s = {spam_ratio:.2f}x a run")
        if spam_ratio > DASH_SPAM_MAX_RATIO:
            problems.append(
                f"spamming the dash averages {spam_ratio:.2f}x the running "
                f"pace (want <= {DASH_SPAM_MAX_RATIO:.2f}x); holding the dash "
                f"key is then simply a faster run, so the dash stops being a "
                f"decision")

    # --- 2c. the hound must be able to bite you --------------------------
    # The dodge is the player's answer to a bite. If it comes back inside the
    # hound's whole bite cycle, no bite is unavoidable and the enemy stops
    # existing as a threat.
    cycle = hound_number("bite_cooldown", "bite_cooldown")
    need = cycle * BITE_CYCLE_MARGIN
    print(f"check_dash: hound bites every {cycle:g}s; one roll is available "
          f"per {dash_cooldown:g}s")
    if dash_cooldown < need:
        problems.append(
            f"the dash cooldown ({dash_cooldown:g}s) is under {need:.2f}s "
            f"({BITE_CYCLE_MARGIN:.2f}x the hound's {cycle:g}s bite cycle), so "
            f"every bite can be rolled through and the hound cannot win")

    # --- 2d. i-frames are a slice, not the whole roll --------------------
    share = invuln / dash_duration if dash_duration > 0.0 else 1.0
    print(f"check_dash: {invuln:g}s of the {dash_duration:g}s roll is "
          f"invulnerable ({share * 100:.0f}%)")
    if share > DASH_INVULN_MAX_SHARE:
        problems.append(
            f"the roll is invulnerable for {share * 100:.0f}% of its length "
            f"(want <= {DASH_INVULN_MAX_SHARE * 100:.0f}%); the whole-move "
            f"window makes the fastest movement and the only safe moment the "
            f"same thing")
    if invuln <= 0.0:
        problems.append("the dash has no i-frames at all, so it cannot slip a "
                        "bite and the hound's lunge is uncounterable")

    # --- 2e. and there must be a bank, not just a timer -------------------
    # A cooldown alone still lets a player hold the key: every 1.7 s, forever,
    # which is exactly "always available, just slower". The charge meter is what
    # makes an early roll cost the option of a later one.
    charges = number(text, r"@export var dash_charges: int = (\d+)",
                     "dash_charges")
    recharge = number(
        text, r"@export var dash_recharge_time: float = ([\d.]+)",
        "dash_recharge_time")
    spend = re.search(r"_dash_charge = maxf\(0\.0, _dash_charge - 1\.0\)", text)
    gated = re.search(r"_dash_charge < 1\.0", text)
    print(f"check_dash: {charges:.0f} rolls banked, one back every {recharge:g}s")
    if charges < 1:
        problems.append("dash_charges is 0 or negative, so the roll cannot be "
                        "used at all")
    if spend is None:
        problems.append("nothing spends the dash meter, so it never runs out")
    if gated is None:
        problems.append("try_dash() does not check the meter, so an empty bank "
                        "still rolls - the meter is decoration")
    if recharge <= 0.0:
        problems.append("dash_recharge_time is zero, so a spent roll is free")
    # The HUD must show the bank, not the timer: a bar that fills while the
    # player has no roll left is telling them the opposite of the truth.
    frac = re.search(r"func dash_cooldown_fraction\(\)[\s\S]*?\n\n\n", text)
    if frac is None or "_dash_charge" not in frac.group(0):
        problems.append("dash_cooldown_fraction() does not read the charge "
                        "meter, so the HUD bar disagrees with what he can do")

    # --- 3. a rooted verb may not play a moving sheet --------------------
    brace = re.search(r"func try_brace\(\) -> void:[\s\S]*?\n\n\n", text)
    if brace is None:
        problems.append("player.gd: cannot find try_brace()")
    else:
        body = brace.group(0)
        for sheet in ("_roll_anim", "_slide_anim"):
            if re.search(rf"_play_reaction\({sheet}\)", body):
                problems.append(
                    f"player.gd: try_brace() plays {sheet}, but the guard does "
                    f"not move the player - that is a roll on the spot, which "
                    f"is what a player sees as a bug")
        if "velocity" in body:
            problems.append(
                "player.gd: the guard touches velocity; it is supposed to slow "
                "him, not move him")

    # --- 3b. the MOVING verb must be reachable from the mouse -----------
    # The roll is the dash. A player who was told "right click is rolling" and
    # gets a root-the-player guard has been told the truth about the art and a
    # lie about the button. This is the exact pair that failed in the field.
    mouse = re.search(r"func _unhandled_input\([^)]*\)[\s\S]*?\n\n\n", text)
    if mouse is None:
        problems.append("player.gd: cannot find _unhandled_input()")
    else:
        body = mouse.group(0)
        right = re.search(r"MOUSE_BUTTON_RIGHT:\s*\n\s*([a-z_]+)\(", body)
        if right is None:
            problems.append("player.gd: right click is unbound, so the roll has "
                            "no mouse binding at all")
        elif right.group(1) != "try_dash":
            problems.append(
                f"player.gd: right click calls {right.group(1)}(), not "
                f"try_dash() - the roll IS the dash, and this is how the roll "
                f"went missing for a mouse player")

    # --- 4. the dash's own style must be a moving sheet -----------------
    if style is None:
        problems.append("player.gd: cannot find dash_style")
    elif style.group(1) not in ("0", "1"):
        problems.append(f"player.gd: dash_style is {style.group(1)}, not a style")
    visual = re.search(r"func play_dash_visual\(\) -> void:[\s\S]*?\n\n\n", text)
    if visual is None:
        problems.append("player.gd: cannot find play_dash_visual()")
    else:
        body = visual.group(0)
        if "_roll_anim" not in body and "_slide_anim" not in body:
            problems.append(
                "player.gd: play_dash_visual() picks no locomotion sheet, so "
                "the dash has no drawing of its own")

    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_dash: the dash covers ground a run cannot, and no rooted verb "
          "is playing a move's animation")
    return 0


if __name__ == "__main__":
    sys.exit(main())
