#!/usr/bin/env python3
"""Check that the sword toggle is wired end to end.

The toggle is one boolean with a handful of consequences, and every one of them
is a place where it can be half-implemented and still look fine:

  * the state exists but no key reaches it, so it is decorative;
  * the key fires but nothing swaps the drawing set, so the sword stays in his
    hand while the game believes it is away;
  * the set swaps but a swing still kills, so sheathing is free;
  * the speed bonus exists with no ceiling, so the hounds stop mattering;
  * the HUD says nothing, so the state is invisible and the button reads as dead.

Each of those is checked here rather than trusted.

    python3 tools/check_sword_toggle.py

Exit code 1 if any consequence is missing.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLAYER = ROOT / "scripts" / "player.gd"
SWORD = ROOT / "scripts" / "sword_state.gd"
MAIN = ROOT / "scripts" / "main.gd"
ART = ROOT / "assets" / "sprites" / "character"
BARE = ROOT / "assets" / "sprites" / "character_unarmed"

# A swift hound is base_speed * 1.22 = 3.48 m/s. The sheathed bonus keeps him
# ahead of that, so it buys distance and a better start - but a runaway bonus
# would make "draw the sword" pointless, which is the opposite of what the
# toggle is for.
SWIFT_HOUND_SPEED = 3.48
MAX_SHEATHED_SPEED = 5.0


def strip_comments(source: str) -> str:
    return "\n".join(line.split("#", 1)[0] for line in source.split("\n"))


def main() -> int:
    problems: list[str] = []

    if not SWORD.exists():
        print("  FAIL scripts/sword_state.gd is missing")
        return 1

    player = PLAYER.read_text()
    player_code = strip_comments(player)
    sword = SWORD.read_text()
    main_src = MAIN.read_text()
    # Comments must not count as wiring: a commented-out connect matched the
    # raw text and let a silent HUD pass this gate.
    main_code = strip_comments(main_src)

    # --- 1. both drawing sets exist and are separate -----------------------
    if not ART.is_dir() or not BARE.is_dir():
        problems.append(
            f"expected both drawing sets: {ART.name}/ and {BARE.name}/")
    elif ART.resolve() == BARE.resolve():
        problems.append("the armed and bare sets resolve to the same directory")

    # --- 2. a key reaches the toggle --------------------------------------
    if "sheath" not in player_code:
        problems.append("player.gd: no 'sheath' action - nothing can toggle the "
                        "sword")
    if "toggle_sword()" not in player_code:
        problems.append("player.gd: no toggle_sword(), so the action does "
                        "nothing")
    if "Player.VERB_KEYS" not in main_src:
        problems.append(
            "main.gd: the InputMap is not built from Player.VERB_KEYS, so the "
            "new action may exist on one side only")

    # --- 3. the toggle swaps the art --------------------------------------
    if "anim_dir()" not in player_code:
        problems.append(
            "player.gd: the toggle never asks for the other drawing set - the "
            "sprite would keep the sword in his hand while the game says it is "
            "away")
    if "load_from_dir" not in player_code:
        problems.append("player.gd: the clip set is never reloaded")

    # --- 4. speed bonus, with a ceiling -----------------------------------
    scale = re.search(r"sheathed_speed_scale: float = ([\d.]+)", sword)
    speed = re.search(r"@export var move_speed: float = ([\d.]+)", player)
    if scale is None:
        problems.append("sword_state.gd: no sheathed_speed_scale")
    elif speed is not None:
        top = float(speed.group(1)) * float(scale.group(1))
        if top > MAX_SHEATHED_SPEED:
            problems.append(
                f"sword_state.gd: sheathed speed {top:.2f} m/s is above the "
                f"{MAX_SHEATHED_SPEED} m/s cap - a swift hound runs "
                f"{SWIFT_HOUND_SPEED} m/s, so this is beyond a head start and "
                f"into making combat optional")
            # Still worth stating when it is a genuine advantage, because the
            # whole point is that it IS one.
            if top > SWIFT_HOUND_SPEED:
                print(f"  note  sheathed {top:.2f} m/s beats a swift hound's "
                      f"{SWIFT_HOUND_SPEED} m/s: a head start, not immunity")
    if "speed_scale()" not in player_code:
        problems.append("player.gd: move_speed never reads the sword state, so "
                        "sheathing changes nothing but the art")

    # --- 5. sheathed cannot kill ------------------------------------------
    if "SwordState.armed_now(" not in player_code:
        problems.append(
            "player.gd: the strike does not consult the sword state, so a swing "
            "would still kill with the blade away - sheathing would be free")
    elif not re.search(r"if armed and hound\.hurt\(", player_code):
        problems.append(
            "player.gd: the kill is not gated on the sword state at the point "
            "the hound is damaged")

    # --- 6. the state is announced ----------------------------------------
    if "sword.changed.connect" not in main_code:
        problems.append("main.gd: nothing listens to the sword changing, so the "
                        "player is never told which state they are in")
    if "refused.connect" not in main_code:
        problems.append(
            "main.gd: pressing the key in the state it is already in is silent, "
            "which reads as a dead control")

    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_sword_toggle: one key reaches both states, the art swaps, the "
          "kill is gated, the speed bonus is capped, and the change is announced")
    return 0


if __name__ == "__main__":
    sys.exit(main())
