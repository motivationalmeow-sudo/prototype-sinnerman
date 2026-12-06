#!/usr/bin/env python3
"""Check the corridor has a rhythm: a place to run, and a reason to stop.

Every pit in this level was the same idea at the same scale. Between the first
two rooms the longest stretch of unbroken floor was 4.4 m - so the corridor was
a metronome, not a place: hop, hop, hop, fight. A jump course with no run in it
never asks the player to move the way the game is built to move.

So each stretch between two rooms has to contain at least one real run, and no
run may become a runway:

  1. **At least `MIN_RUN` metres of unbroken floor** in every gap between
     rooms. Unbroken means no pit - a step up is fine, since a step is a jump
     the player was going to make anyway and the hounds cannot follow.
  2. **No more than `MAX_RUN` metres** anywhere, rooms included. An open
     stretch should be somewhere to get moving, not a straight line that
     outlives the camera's look-ahead.
  3. **At least three floor heights** in each gap between rooms. The corridor
     was flat enough that 14 of its blocks sat at y=0; height is what makes a
     silhouette read as ground rather than as a seam.

    python3 tools/check_corridor_shape.py

Exit code 1 if the corridor is a metronome, a runway, or a flat line.
"""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

## Shortest run of unbroken floor that counts as somewhere to run.
##
## 8 m is two and a half seconds at the walking pace - long enough that the run
## key has somewhere to matter and the camera's look-ahead shows you what is
## coming, short enough to fit inside a 21-23 m stretch that also has to climb
## two or three ledges. Asking for 12 m left no room for the climb, which is
## the other half of what makes a stretch read as ground.
MIN_RUN = 8.0
## Longest unbroken floor allowed. Past this the camera look-ahead (1.1 m at
## 4 m/s) stops telling you anything and the screen is a wall of floor.
MAX_RUN = 30.0
## Distinct floor heights a stretch between rooms must use.
MIN_HEIGHTS = 3


def _tools():
    here = str(Path(__file__).resolve().parent)
    if here not in sys.path:
        sys.path.insert(0, here)
    import check_arena_floor as arenas
    import level_scene
    return arenas, level_scene


def runs_between(solids, lo: float, hi: float) -> list[tuple[float, float]]:
    """Pit-free stretches of floor inside [lo, hi], as (start, length)."""
    clipped = []
    for x0, x1, _t in solids:
        a, b = max(x0, lo), min(x1, hi)
        if b > a:
            clipped.append((a, b))
    clipped.sort()
    out = []
    cur_start, cur_end = clipped[0]
    for a, b in clipped[1:]:
        if abs(a - cur_end) < 1e-6:
            cur_end = b
        else:
            out.append((cur_start, cur_end - cur_start))
            cur_start, cur_end = a, b
    out.append((cur_start, cur_end - cur_start))
    return out


def main() -> int:
    arenas, level_scene = _tools()
    solids = level_scene.solids()
    centres, radius = arenas.arenas()
    if not solids:
        raise SystemExit("check_corridor_shape: no solids parsed")
    if len(centres) < 2:
        raise SystemExit("check_corridor_shape: need at least two arenas")

    # The room's own extents, so a "between rooms" stretch starts where the
    # room's floor ends rather than where its centre is.
    rooms = []
    for centre in centres:
        span = arenas.room_span(solids, centre)
        if span is None:
            raise SystemExit(f"check_corridor_shape: no room at x={centre:.0f}")
        lo, hi, _top = span
        rooms.append((solids[lo][0], solids[hi][1]))

    problems: list[str] = []
    print(f"check_corridor_shape: {len(rooms)} rooms, "
          f"looking for {MIN_RUN:.0f}..{MAX_RUN:.0f} m runs")

    for i in range(len(rooms) - 1):
        lo, hi = rooms[i][1], rooms[i + 1][0]
        if hi - lo <= 0.0:
            continue
        stretches = runs_between(solids, lo, hi)
        longest = max(stretches, key=lambda s: s[1])
        heights = sorted({round(t, 2) for x0, x1, t in solids
                          if x1 > lo and x0 < hi})
        print(f"  gap {lo:.1f}..{hi:.1f} ({hi - lo:.1f} m): "
              f"longest run {longest[1]:.1f} m at x={longest[0]:.1f}, "
              f"{len(heights)} height(s)")
        if longest[1] < MIN_RUN:
            problems.append(
                f"between x={lo:.0f} and x={hi:.0f} the longest unbroken floor "
                f"is {longest[1]:.1f} m (want {MIN_RUN:.0f}) - the corridor is "
                f"a metronome of hops with nowhere to run")
        if len(heights) < MIN_HEIGHTS:
            problems.append(
                f"between x={lo:.0f} and x={hi:.0f} the floor uses "
                f"{len(heights)} height(s) ({', '.join(f'{h:g}' for h in heights)}); "
                f"the corridor is a flat line")

    # Everywhere, rooms included: no stretch may become a runway.
    for start, length in runs_between(solids, solids[0][0], solids[-1][1]):
        if length > MAX_RUN:
            problems.append(
                f"there is {length:.1f} m of unbroken floor from x={start:.0f} "
                f"(over the {MAX_RUN:.0f} m limit) - an open stretch has become "
                f"a runway")

    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_corridor_shape: every stretch between rooms has a run in it, "
          "none of them is a runway, and the ground changes height")
    return 0


if __name__ == "__main__":
    sys.exit(main())
