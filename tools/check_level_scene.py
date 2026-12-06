#!/usr/bin/env python3
"""The level scene must still describe a completable corridor.

The level used to be const arrays in scripts/level.gd. It is now real nodes in
scenes/level.tscn, which is a better thing to edit but a worse thing to have
silently rot: nothing stops a floor being dragged into a 6 m gap in the editor,
and no engine error would tell you.

This gate reads the scene the way level.gd does and asserts the layout is still
walkable end to end:

  * every floor block has a sane size and is where it says it is;
  * the corridor starts at the spawn and reaches the portal;
  * no gap exceeds the jump reach (check_level proves the arc; this proves the
    jump is there at all);
  * soul and heart markers sit above real floor, not in a gap;
  * checkpoints are on solid ground and include the spawn.

    python3 tools/check_level_scene.py
"""

from __future__ import annotations

import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, HERE)

import level_scene  # noqa: E402

ROOT = HERE.parent
MAIN = ROOT / "scripts" / "main.gd"
PLAYER = ROOT / "scripts" / "player.gd"

# From check_jump.py's simulation; a standing jump covers less, so anything
# inside this is jumpable from a run.
RUNNING_REACH = 2.53


def main() -> int:
    problems: list[str] = []
    spans = level_scene.solids()

    if not spans:
        print("  FAIL scenes/level.tscn has no Floor blocks")
        return 1

    # --- 1. every floor is a real block ---------------------------------
    for x0, x1, top in spans:
        if x1 <= x0:
            problems.append(f"floor {x0}..{x1} has no width")
        if x1 - x0 < 0.5:
            problems.append(f"floor {x0}..{x1} is {x1 - x0:.2f} m wide - too "
                            f"small to stand on")

    # --- 2. the corridor spans spawn to portal --------------------------
    first_x = spans[0][0]
    last_x = spans[-1][1]
    if first_x > 1.2:
        problems.append(f"the corridor starts at x {first_x}, but the player "
                        f"spawns at x 1.2 - he would fall")
    if last_x < 167.0:
        problems.append(f"the corridor ends at x {last_x}, but the portal is "
                        f"at x 167 - it would float over a gap")

    # --- 3. no unjumpable gap -------------------------------------------
    for (_a0, a1, a_top), (b0, _b1, b_top) in zip(spans, spans[1:]):
        gap = b0 - a1
        if gap <= 0.0:
            continue
        if gap > RUNNING_REACH:
            problems.append(
                f"gap {a1:.1f}..{b0:.1f} is {gap:.2f} m, past the "
                f"{RUNNING_REACH} m running jump - the run cannot be finished")

    # --- 4. pickups hang over real floor --------------------------------
    for name, marks in (("soul", level_scene.soul_spots()),
                        ("heart", level_scene.heart_spots())):
        for x, y in marks:
            ground = level_scene.ground_height_at(x, spans)
            if abs(y - ground) > 3.0:
                problems.append(
                    f"{name} at x {x:.1f} sits at y {y:.2f} but the floor "
                    f"there is y {ground:.2f} - it would be unreachable")

    if not level_scene.soul_spots():
        problems.append("no soul markers - the run cannot be completed")
    if not level_scene.heart_spots():
        problems.append("no heart markers")

    # --- 5. checkpoints are on ground and cover the spawn ---------------
    marks = level_scene.checkpoints()
    if not marks:
        problems.append("no checkpoints - a fall would have nowhere to respawn")
    else:
        if min(marks) > 1.2:
            problems.append(f"the first checkpoint is at x {min(marks)}, after "
                            f"the spawn at x 1.2")
        for x in marks:
            if not any(x0 <= x <= x1 for x0, x1, _t in spans):
                problems.append(f"checkpoint at x {x} is over a gap - respawning "
                                f"there would drop the player")
        if max(marks) < 120.0:
            problems.append(f"the last checkpoint is at x {max(marks)}; zone 4 "
                            f"(x 126..168) has no respawn behind it")

    print(f"level scene: {len(spans)} floors, x {first_x:.1f} .. {last_x:.1f}")
    print(f"  {len(level_scene.soul_spots())} soul markers, "
          f"{len(level_scene.heart_spots())} heart markers, "
          f"{len(marks)} checkpoints")
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("OK — the scene describes a complete, jumpable corridor")
    return 0


if __name__ == "__main__":
    sys.exit(main())
