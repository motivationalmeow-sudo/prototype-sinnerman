#!/usr/bin/env python3
"""Check that every arena is a room you can actually fight in.

The wave director spawns a wave when the player crosses into a circle of radius
`ARENA_TRIGGER_RADIUS` around each `ARENA_X`. That circle is the room. It was
never checked against the floor, and the scoreboard was not kind:

    x= 40  10.4 m of 14 m floor, 3 pits inside the circle
    x= 80  10.4 m of 14 m floor, 4 pits inside the circle
    x=120   9.8 m of 14 m floor, 3 pits inside the circle
    x=160  11.8 m of 14 m floor, 2 pits inside the circle

So every fight happened in a room that was a quarter holes. The corridor is a
jumping course; the rooms are where the fight is, and a fight wants a floor.

Two rules, both learned the hard way while carving the rooms out:

  1. **The room's own floor is one continuous surface.** A pit in the middle of
     a wave is a fall the player did not choose, and a hound that walks into it
     falls out of the world - run-ending or run-stalling, never difficulty.
  2. **The room is one height.** The player cannot walk up a ledge: every
     height change in this game is a jump. A room with three heights in it has
     a staircase in the middle of the fight, and the hounds cannot climb it.

The step INTO a room is deliberately not checked here. It is a jump like any
other, and `check_level.py` already proves every jump in the level is inside
the arc - including the one that puts a room above its approach.

    python3 tools/check_arena_floor.py

Exit code 1 if any arena sits over broken or stepped ground.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIRECTOR = ROOT / "scripts" / "wave_director.gd"


def _solids():
    here = str(Path(__file__).resolve().parent)
    if here not in sys.path:
        sys.path.insert(0, here)
    import level_scene
    return level_scene.solids()


def arenas() -> tuple[list[float], float]:
    text = DIRECTOR.read_text()
    xs = re.search(r"ARENA_X[^=]*=\s*\[([^\]]*)\]", text)
    if xs is None:
        raise SystemExit("check_arena_floor: cannot find ARENA_X in wave_director.gd")
    values = [float(v) for v in xs.group(1).split(",") if v.strip()]
    radius = re.search(r"ARENA_TRIGGER_RADIUS[^=]*=\s*([\d.]+)", text)
    if radius is None:
        raise SystemExit("check_arena_floor: cannot find ARENA_TRIGGER_RADIUS")
    return values, float(radius.group(1))


def room_span(solids, centre: float) -> tuple[int, int, float] | None:
    """The contiguous run of floor at the room's own height, as an index span.

    The room is whatever floor the centre block belongs to and touches: blocks
    that share its height and meet it edge to edge. A pit ends the room, which
    is exactly what rule 1 is about.
    """
    start = next((i for i, r in enumerate(solids) if r[0] <= centre <= r[1]), None)
    if start is None:
        return None
    top = solids[start][2]
    lo = start
    while lo > 0 and abs(solids[lo - 1][2] - top) < 1e-6 \
            and abs(solids[lo - 1][1] - solids[lo][0]) < 1e-6:
        lo -= 1
    hi = start
    while hi + 1 < len(solids) and abs(solids[hi + 1][2] - top) < 1e-6 \
            and abs(solids[hi][1] - solids[hi + 1][0]) < 1e-6:
        hi += 1
    return lo, hi, top


def main() -> int:
    solids = _solids()
    centres, radius = arenas()
    if not solids:
        raise SystemExit("check_arena_floor: no solids parsed out of level.tscn")
    if not centres:
        raise SystemExit("check_arena_floor: no arenas declared")

    problems: list[str] = []
    print(f"check_arena_floor: {len(centres)} arenas, "
          f"trigger radius {radius:.1f} m")

    for centre in centres:
        lo_x, hi_x = centre - radius, centre + radius
        span = room_span(solids, centre)
        if span is None:
            problems.append(f"no floor under the arena centre x={centre:.0f}")
            continue
        lo, hi, top = span
        room_len = solids[hi][1] - solids[lo][0]

        # Heights present inside the trigger circle, not counting the room's.
        in_circle = [r for r in solids if r[1] > lo_x and r[0] < hi_x]
        other = sorted({round(r[2], 3) for r in in_circle if abs(r[2] - top) > 1e-6})

        # Pits inside the room: a gap between two pieces of the room's floor.
        holes = []
        for i in range(lo, hi):
            gap = solids[i + 1][0] - solids[i][1]
            if gap > 1e-6:
                holes.append((solids[i][1], gap))

        state = "ok" if not holes else "BROKEN"
        print(f"  x={centre:5.1f}  room {room_len:4.1f} m at y={top:g}, "
              f"{len(other)} other height(s), {len(holes)} hole(s)  {state}")

        for gap0, gap in holes:
            problems.append(
                f"the floor under the arena at x={centre:.0f} is broken by a "
                f"{gap:.1f} m pit at x={gap0:.1f} - the fight happens on "
                f"jumping ground, and a hound that walks in falls out of the run")
        if other:
            problems.append(
                f"the arena at x={centre:.0f} has floor at "
                f"{', '.join(f'y={h:g}' for h in other)} besides its own "
                f"y={top:g}; the player cannot walk up a ledge and the hounds "
                f"cannot climb at all, so this is a staircase in the fight")

    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_arena_floor: every arena is one flat, unbroken room - "
          "somewhere to fight rather than more corridor")
    return 0


if __name__ == "__main__":
    sys.exit(main())
