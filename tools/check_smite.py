#!/usr/bin/env python3
"""The smite must be visible, and it must point the way he swings.

The attack sheet is drawn front-on - shoulders square to the camera, both arms
out symmetrically - so the pose itself has no direction. Mirroring it for
"facing left" changes nothing, which is why the smite read as him standing
still. The strike has to be carried by something that DOES have direction.

This gate holds the three parts of that together:

  1. a strike node exists in the player scene, and the script fires it;
  2. it is emitted toward `_attack_facing`, not in a fixed direction, so a
     left-hand swing does not flash to the right;
  3. the animation is still played - the burst is a cue on top of the sheet,
     not a replacement for it.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLAYER = ROOT / "scripts" / "player.gd"
SCENE = ROOT / "scenes" / "player.tscn"

BURST = "SmiteArc"


def strip_comments(source: str) -> str:
    return re.sub(r"(?m)(?<!\\)#.*$", "", source)


def check() -> list[str]:
    problems: list[str] = []
    code = strip_comments(PLAYER.read_text())
    scene = SCENE.read_text()

    # --- 1. the node is in the scene and the script knows about it -------
    if f'name="{BURST}"' not in scene:
        problems.append(f"player.tscn: no {BURST} node - the smite has nothing "
                        f"to show, because the sheet cannot show direction")
    if f"${BURST}" not in code:
        problems.append(f"player.gd: {BURST} is never referenced, so it would "
                        f"never fire")

    # --- 2. try_attack fires it ------------------------------------------
    attack = re.search(r"func try_attack\(\)[\s\S]*?\n\n\n", code)
    if attack is None:
        problems.append("player.gd: cannot find try_attack()")
        return problems
    body = attack.group(0)
    if "_play_smite_arc()" not in body:
        problems.append("player.gd: try_attack() never plays the strike burst")
    if "_play_reaction(_attack_anim)" not in body:
        problems.append("player.gd: try_attack() no longer plays the attack "
                        "sheet - the burst is a cue on top of it, not a swap")
    if "_set_facing(_attack_facing.x)" not in body:
        problems.append("player.gd: try_attack() does not set the facing before "
                        "the swing")

    # --- 3. the burst follows the swing direction ------------------------
    arc = re.search(r"func _play_smite_arc\(\)[\s\S]*?\n\n\n", code)
    if arc is None:
        problems.append("player.gd: no _play_smite_arc()")
        return problems
    arc_body = arc.group(0)
    if not re.search(r"direction\s*=\s*Vector3\(\s*dir", arc_body):
        problems.append("player.gd: _play_smite_arc() does not aim the burst "
                        "along the swing - a left swing would flash right")
    if "_attack_facing" not in arc_body:
        problems.append("player.gd: _play_smite_arc() ignores _attack_facing, "
                        "so the burst cannot follow the swing")
    if "emitting = true" not in arc_body:
        problems.append("player.gd: _play_smite_arc() never turns the burst on")
    if "restart()" not in arc_body:
        problems.append("player.gd: _play_smite_arc() never restarts the "
                        "one-shot, so only the first smite of a run shows")

    return problems


def main() -> int:
    for path in (PLAYER, SCENE):
        if not path.exists():
            print(f"check_smite: missing {path.relative_to(ROOT)}")
            return 1
    problems = check()
    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_smite: the strike is visible and follows the swing")
    return 0


if __name__ == "__main__":
    sys.exit(main())
