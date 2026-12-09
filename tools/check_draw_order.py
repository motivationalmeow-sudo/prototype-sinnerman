#!/usr/bin/env python3
"""Nothing in the world may be drawn over the character.

The gate structure was given `render_priority = 1` while the player's sprite
had no priority at all. For a billboard that is not a tie-break - it is a HARD
override of depth sorting, so the gate painted over the player even though the
player stands 0.14 m in FRONT of it. The screenshot showed a grey column
running straight through his body, and the report was the plainest possible
description of the cause: "the player should appear in front of the gate".

The shrines had the same override. Both sets were there to make the structure
sort over the LEVEL, which it already did by depth - the priority was fighting
a correct sort, not fixing an incorrect one.

So this gate makes the ordering explicit and keeps it:

  1. the player's billboard must declare a render_priority, because it is the
     reference every other sprite is ordered against;
  2. nothing that is part of the WORLD may meet or exceed it. The gate, the
     shrines and the hounds are all things he must be able to stand in front
     of;
  3. small floating pickups may be above him - a soul reads as a light in
     front of the lane - but they must SAY so with a priority well clear of
     the player's, not by accident;
  4. no scene may set a render_priority of 0 or 1 as a way of "putting
     something on top": that shorthand is what caused this.

    python3 tools/check_draw_order.py

Exit code 1 on any inversion.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCENES = ROOT / "scenes"

## Scenes that are part of the world: the character must be able to stand in
## front of every one of them.
WORLD = {"exit_portal", "shrine", "enemy", "lord", "level", "block", "rock"}
## Scenes allowed above the player, and why.
ABOVE = {"pickup": "a soul reads as a light floating in front of the lane"}

PRIORITY_RE = re.compile(r"^render_priority = (-?\d+)$", re.M)


def priorities(scene: Path) -> list[int]:
    return [int(v) for v in PRIORITY_RE.findall(scene.read_text())]


def main() -> int:
    problems: list[str] = []

    player = priorities(SCENES / "player.tscn")
    if not player:
        problems.append(
            "scenes/player.tscn declares no render_priority: a billboard with "
            "no priority sorts by depth, and any world billboard that HAS one "
            "will be painted over him regardless - which is how a grey gate "
            "column ended up drawn through his body")
        player_level = 0
    else:
        player_level = max(player)

    for scene in sorted(SCENES.glob("*.tscn")):
        name = scene.stem
        values = priorities(scene)
        if not values:
            continue
        for value in values:
            if name in WORLD and value >= player_level:
                problems.append(
                    f"scenes/{name}.tscn sets render_priority = {value}, which "
                    f"is >= the player's {player_level}: it will be drawn OVER "
                    f"the character. World geometry must sort by depth behind "
                    f"him")
            if name in ABOVE:
                if value <= player_level:
                    problems.append(
                        f"scenes/{name}.tscn sets render_priority = {value}, "
                        f"below the player's {player_level}, but it is meant to "
                        f"float in front: {ABOVE[name]}")
            if value in (0, 1):
                problems.append(
                    f"scenes/{name}.tscn uses render_priority = {value} as a "
                    f"shorthand for 'draw on top'. On a billboard that is not a "
                    f"nudge, it is an override, and 0/1 is how the gate ended "
                    f"up drawn through the player")

    # The exit gate shares the player's X lane but must sit behind his sprite.
    # Its trigger volume still needs to overlap PLAY_Z so the gate can be entered.
    portal_code = (ROOT / "scripts" / "main.gd").read_text()
    portal_scene = (SCENES / "exit_portal.tscn").read_text()
    offset_match = re.search(
        r"const PORTAL_POSITION := Vector3\([^,]+,\s*[^,]+,\s*Level\.PLAY_Z - ([\d.]+)\)",
        portal_code)
    shape_match = re.search(
        r'\[sub_resource type="BoxShape3D" id="BoxShape3D_gate"\]\s*'
        r'size = Vector3\([^,]+,\s*[^,]+,\s*([\d.]+)\)', portal_scene)
    child_z = [float(z) for z in re.findall(
        r'^position = Vector3\([^,]+,\s*[^,]+,\s*(-?[\d.]+)\)$', portal_scene, re.M)]
    offset = float(offset_match.group(1)) if offset_match else 0.0
    trigger_depth = float(shape_match.group(1)) if shape_match else 0.0
    furthest_forward_child = max(child_z, default=0.0)
    if not offset_match or offset <= furthest_forward_child + 0.1:
        problems.append("exit gate render depth must place its frame and membrane behind the play plane")
    if not shape_match or offset > trigger_depth * 0.5:
        problems.append("exit gate trigger no longer overlaps the player's play-depth lane")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1
    print(f"check_draw_order: player at priority {player_level}, world below it, "
          f"pickups above it on purpose")
    return 0


if __name__ == "__main__":
    sys.exit(main())
