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
ART = ROOT / "assets" / "placeholders" / "sprites" / "character"
BARE = ROOT / "assets" / "placeholders" / "sprites" / "character_unarmed"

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
    elif not (
        re.search(r"if\s*\(\s*armed\s+and\s+hound\.hurt\(", player_code)
        or re.search(r"if armed:\s*\n\s*if hound\.hurt\(", player_code)
    ):
        problems.append(
            "player.gd: the kill is not gated on the sword state at the point "
            "the hound is damaged")

    # --- 6. the player is TOLD, in-game, that the key exists ------------
    # The toggle was fully wired and still reported as missing, because nothing
    # on screen ever named the key. The README did; a player does not read it.
    hud = ROOT / "scripts" / "hud.gd"
    if not hud.exists():
        problems.append("scripts/hud.gd is missing")
    else:
        hud_code = strip_comments(hud.read_text())
        # Scope to the LEGEND. Searching the whole file matched the readout
        # ("SWORD DRAWN"), so the check passed while the control line still
        # omitted the key - the exact bug it was written to catch.
        legend = re.search(r"func _build_help\(\)[\s\S]*?(?=\nfunc |\Z)",
                           hud_code)
        if legend is None:
            problems.append("hud.gd: no _build_help(), so there is no control "
                            "legend on screen at all")
        elif not re.search(r"X\b", legend.group(0)):
            problems.append(
                "hud.gd: the in-game control legend never names the sword key, "
                "so a player who does not read the README has no way to learn "
                "it exists")
        if "func set_weapon" not in hud_code:
            problems.append(
                "hud.gd: no set_weapon() - the state is only ever a message "
                "that disappears, never a readout")
        if "set_weapon" not in main_code:
            problems.append(
                "main.gd: set_weapon() is never called, so the readout would "
                "sit empty for the whole run")
        if "set_weapon" not in player_code:
            pass  # hud is driven from main; this line documents the split

    if "sword.changed.connect" not in main_code:
        problems.append("main.gd: nothing listens to the sword changing, so the "
                        "player is never told which state they are in")
    if "refused.connect" not in main_code:
        problems.append(
            "main.gd: pressing the key in the state it is already in is silent, "
            "which reads as a dead control")

    # --- 7. the two states must be visibly different ---------------------
    # The whole request was "equipped sword vs attacking with fists". If the
    # bare-handed attack still draws the blade arc, the two states look the
    # same at the moment that matters most.
    sword_code = strip_comments(sword)
    if "armed_now" not in sword_code:
        problems.append("sword_state.gd: no armed_now() helper")
    elif "SwordState.armed_now" not in player_code:
        problems.append(
            "player.gd: the strike does not consult armed_now(), so fists and "
            "sword look and behave identically")
    if "hit_frame" not in player_code:
        problems.append(
            "player.gd: the strike frame is not per art set, so the fists use "
            "the sword's timing and connect during the wind-up")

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
