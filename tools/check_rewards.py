#!/usr/bin/env python3
"""Check that the corridor's high ground pays for itself.

`check_corridor_shape` proves every stretch between rooms uses three floor
heights - so the level has high ground in it. It does not prove the high ground
is worth taking, and for a while it was not: a soul sat on the flat of every
stretch and the shelves above were balcony. The player learned that jumping for
the high road bought nothing, which is a lesson that costs the level its whole
vertical dimension.

So: every stretch between rooms must have at least one pickup on its HIGHEST
shelf. Not merely somewhere above the floor - on the top of the climb - because
that is the one detour the player has to decide to make.

The reachability of that shelf is NOT checked here: `check_level.py` already
proves every rise in the level is inside the jump arc, and every pickup is on a
marker the scene places.

    python3 tools/check_rewards.py

Exit code 1 if a stretch's high ground is bare.
"""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

## A pickup is "on the high ground" if it stands within this of the stretch's
## highest floor, and clear of the floor below.
HIGH_GROUND_SLACK = 0.05


def _tools():
    here = str(Path(__file__).resolve().parent)
    if here not in sys.path:
        sys.path.insert(0, here)
    import check_arena_floor as arenas
    import level_scene
    return arenas, level_scene


def main() -> int:
    arenas, level_scene = _tools()
    solids = level_scene.solids()
    centres, _radius = arenas.arenas()
    if not solids or len(centres) < 2:
        raise SystemExit("check_rewards: need a level with at least two arenas")

    # Room extents, so a stretch starts where a room's floor ends.
    edges = []
    for centre in centres:
        span = arenas.room_span(solids, centre)
        if span is None:
            raise SystemExit(f"check_rewards: no room at x={centre:.0f}")
        lo, hi, _top = span
        edges.append((solids[lo][0], solids[hi][1]))

    pickups = [(x, level_scene.ground_height_at(x, solids))
               for x, _y in level_scene.soul_spots()]
    pickups += [(x, level_scene.ground_height_at(x, solids))
                for x, _y in level_scene.heart_spots()]

    problems: list[str] = []
    print(f"check_rewards: {len(pickups)} pickups, "
          f"{len(edges) - 1} stretches between rooms")

    for i in range(len(edges) - 1):
        lo, hi = edges[i][1], edges[i + 1][0]
        if hi - lo <= 0.0:
            continue
        floors = [(t, x0, x1) for x0, x1, t in solids if x1 > lo and x0 < hi]
        if not floors:
            continue
        top, top_x0, top_x1 = max(floors)
        on_top = [x for x, g in pickups
                  if lo <= x <= hi and abs(g - top) <= HIGH_GROUND_SLACK]
        print(f"  {lo:5.1f}..{hi:6.1f}: highest shelf y={top:g} at "
              f"x={top_x0:.1f}..{top_x1:.1f}, {len(on_top)} pickup(s) on it")
        if not on_top:
            problems.append(
                f"the stretch from x={lo:.0f} to x={hi:.0f} has its highest "
                f"ground at y={top:g} (x={top_x0:.1f}..{top_x1:.1f}) and "
                f"nothing worth jumping for up there - the climb is decoration")

    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_rewards: every climb in the corridor has something at the top")
    return 0


if __name__ == "__main__":
    sys.exit(main())
