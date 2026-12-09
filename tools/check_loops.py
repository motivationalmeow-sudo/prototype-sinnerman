#!/usr/bin/env python3
"""Check every one-shot sheet is played once, and only loopable sheets loop.

The bug this exists for: the jump sheet is eight drawings forming ONE arc -
coil, rise, hang, apex, fall, and a last one that gathers the legs. Its JSON
says `"loop": false` and the loader honoured that at build time. Then
`play_looping()`, which every gait clip goes through, flipped the shared
Animation's `loop_mode` to LOOP_LINEAR and never set it back. So the jump
wrapped: the apex re-coiled into the crouch twice a second and the character
appeared to jump over and over without ever landing.

**The artist decides whether a sheet loops.** That answer is in the JSON, it is
per-sheet, and nothing at runtime may overwrite it. There are two ways to get
this wrong, and this gate catches both:

  1. A `loop: false` sheet is played through `play_looping()`, which flips its
     loop mode on. Only the three gaits (idle / walk / run) may go that way.
  2. `play_looping()` clears loop mode too, so a repeated call is not a
     no-op - it would stop the walk cycle dead on its last frame. The flag
     must be one-way: on for looping sheets, untouched otherwise.

    python3 tools/check_loops.py

Exit code 1 if a one-shot sheet is looped, or if play_looping() forces a
non-looping sheet either way.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPRITES = ROOT / "assets" / "placeholders" / "sprites"
CHAR_PLAYER = ROOT / "scripts" / "character_player.gd"
PLAYER = ROOT / "scripts" / "player.gd"
## The playback half of the player moved out of player.gd (which is at its line
## cap) into its own script. The rules below are about "which sheet is played
## how", so they follow the code rather than pinning it to one filename: a gate
## that forces a rule back into a file which cannot hold it is a gate that gets
## worked around.
PRESENTATION = ROOT / "scripts" / "player_presentation.gd"

## Sheets that are allowed to wrap. Everything else in the folders is one-shot,
## and that list comes from the art rather than from this file.
GAITS = ("idle", "walk", "run")


def read_loops() -> dict[str, list[str]]:
    """Clip name -> which sprite folders draw it as looping."""
    loops: dict[str, list[str]] = {}
    for path in sorted(SPRITES.glob("*/*.json")):
        try:
            data = json.loads(path.read_text())
        except (OSError, ValueError):
            continue
        name = str(data.get("anim", path.stem))
        if bool(data.get("loop", False)):
            loops.setdefault(name, []).append(path.parent.name)
    return loops


def main() -> int:
    if not CHAR_PLAYER.exists() or not PLAYER.exists():
        print("check_loops: FAIL - character_player.gd or player.gd is missing")
        return 1

    char = CHAR_PLAYER.read_text()
    player = PLAYER.read_text() + "\n" + PRESENTATION.read_text()
    loops = read_loops()
    problems: list[str] = []

    # --- 1. the art says which clips loop ------------------------------
    if not loops:
        problems.append("no sheet in assets/sprites declares `loop: true` - the "
                        "loader reads that flag, so something is wrong with the "
                        "data rather than the code")
    print("check_loops: sheets drawn to loop: "
          + (", ".join(sorted(loops)) or "NONE"))
    unexpected = sorted(set(loops) - set(GAITS))
    if unexpected:
        problems.append(f"{', '.join(unexpected)} is drawn as a loop but is not "
                        f"a gait; either the art or GAITS is wrong")
    missing = sorted(set(GAITS) - set(loops))
    if missing:
        problems.append(f"{', '.join(missing)} is a gait but its sheet does not "
                        f"loop - it would freeze on the last drawing")

    # --- 2. play_looping() must not force a non-looping sheet -----------
    fn = re.search(r"func play_looping\([^)]*\)[\s\S]*?\n\n\n", char)
    if fn is None:
        problems.append("character_player.gd: cannot find play_looping()")
    else:
        body = fn.group(0)
        # It must consult the clip's own flag rather than unconditionally
        # setting LOOP_LINEAR.
        if "clip_loops(" not in body:
            problems.append(
                "character_player.gd: play_looping() does not consult "
                "clip_loops(), so it would force ANY sheet it is handed to "
                "wrap - this is exactly how the jump arc was looped")
        if re.search(r"anim\.loop_mode\s*=\s*LOOP_LINEAR", body) and \
                "clip_loops(" not in body:
            problems.append(
                "character_player.gd: play_looping() sets LOOP_LINEAR "
                "unconditionally")
        # Setting LOOP_NONE here would stop a walk cycle on its last frame.
        if re.search(r"anim\.loop_mode\s*=\s*LOOP_NONE", body):
            problems.append(
                "character_player.gd: play_looping() clears loop mode; a "
                "second call for the same gait would freeze the walk cycle")

    # --- 2b. a GAIT must never take the one-shot path --------------------
    # The gate above checks that the one-shot path is USED, which it was. It
    # never checked that the gaits stay OUT of it, and that is the bug that
    # shipped: play_locomotion() was rewritten to call play_once_and_hold(), so
    # walk, run and idle played their cycle once and then froze on the last
    # drawing for as long as the player kept moving.
    #
    # The two helpers are mirrors of each other, so the rule is a pair: the
    # gait helper wraps, the airborne helper holds. Each is read as a body and
    # asserted, rather than trusting that a correct-looking function was not
    # later made incorrect.
    gait = re.search(r"func play_locomotion\([^)]*\)[\s\S]*?\n\n\n",
                     PRESENTATION.read_text())
    if gait is None:
        problems.append("player_presentation.gd: no play_locomotion(), so the "
                        "gaits have no looping path at all")
    elif "play_looping" not in gait.group(0):
        problems.append(
            "player_presentation.gd: play_locomotion() does not call "
            "play_looping() - walk, run and idle would play once and freeze on "
            "their last drawing mid-stride")
    elif "play_once_and_hold" in gait.group(0):
        problems.append(
            "player_presentation.gd: play_locomotion() calls "
            "play_once_and_hold() - that is the ONE-SHOT path, so the gaits "
            "stop dead on their final frame. This is exactly the freeze that "
            "shipped.")

    # Any `play_looping(_jump_anim)` or similar in player.gd is the bug back.
    for call in re.finditer(r"play_looping\(([^)]*)\)", player):
        arg = call.group(1).strip()
        if any(one_shot in arg for one_shot in ("jump", "roll", "slide",
                                                "attack", "hit", "death")):
            problems.append(
                f"player.gd: play_looping({arg}) - that sheet is a one-shot; "
                f"use play_once_and_hold() so it holds its last drawing "
                f"instead of wrapping")
    if "play_once_and_hold" not in char:
        problems.append("character_player.gd: no play_once_and_hold() - the "
                        "only way to stop a one-shot is to leave it looping")
    # The jump sheet must reach play_once_and_hold(). It goes via the helper
    # that also owns the "which sheet is current" bookkeeping, so the call is
    # checked where the sheet is chosen rather than where it is played.
    # The sheet name is a parameter, and the methods now live on
    # PlayerPresentation after the split, so neither the argument's name nor
    # the function's location is part of the rule. What is asserted is that a
    # one-shot helper exists and that it does BOTH of the things a one-shot
    # needs: hold rather than wrap, and reset the inherited speed_scale.
    airborne = re.search(r"func _play_airborne\([^)]*\)[\s\S]*?\n\n\n",
                         player)
    holder = re.search(r"func play_airborne\([^)]*\)[\s\S]*?\n\n\n",
                       PRESENTATION.read_text())
    body = (airborne.group(0) if airborne else "") \
        + (holder.group(0) if holder else "")
    if not body:
        problems.append("no _play_airborne()/play_airborne() helper - a "
                        "one-shot sheet played through play_looping() will loop")
    elif "play_once_and_hold" not in body:
        problems.append("the airborne helper does not call "
                        "play_once_and_hold(), so the jump will wrap")
    # speed_scale belongs to the AnimationPlayer, not the clip: every one-shot
    # verb sets it, so an airborne clip that does not reset it inherits the last
    # verb's stretch. A jump after a dash ran at 1.45x.
    elif "reset_timing" not in body:
        problems.append(
            "the airborne helper does not reset the clip's timing, so an "
            "ordinary jump after a dash inherits the dash's speed_scale and "
            "plays too fast")
    if not re.search(r"_play_airborne\(_jump_anim\)", player):
        problems.append("player.gd: nothing plays the jump sheet through "
                        "_play_airborne(), so the jump will loop again")

    # --- 4. a gait starts at its drawn rate ------------------------------
    # A one-shot pins speed_scale to stretch itself over a gameplay window. The
    # guard is the extreme case: the 0.250 s flinch pinned over 0.60 s is 0.42x.
    # Nothing reset it, so the idle sheet that took over ran at 0.42x - 400 ms
    # per drawing instead of 167 - and read as frozen. Walk and run healed
    # themselves because _update_gait() assigns speed_scale every frame; idle
    # has no gait owner, which is why only SOME animations froze.
    if gait is not None and "reset_timing" not in gait.group(0):
        problems.append(
            "player_presentation.gd: play_locomotion() never resets the clip's "
            "timing, so a gait that follows a stretched one-shot inherits its "
            "speed_scale - the guard leaves idle running at 0.42x, which reads "
            "as a frozen character")

    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_loops: the gaits wrap, every other sheet plays once and holds "
          "its last drawing")
    return 0


if __name__ == "__main__":
    sys.exit(main())
