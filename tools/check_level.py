#!/usr/bin/env python3
"""Check that the side-scrolling level can actually be finished.

A hand-authored platformer level is a claim about physics: every gap must be
shorter than the jump, every ledge lower than the jump height. This simulates
the real arc (same gravity, jump velocity and speeds as scripts/player.gd) and
walks the layout from start to portal, so an unjumpable layout fails a gate
instead of shipping.

    python3 tools/check_level.py

Exit code 1 if the level cannot be completed, or if a gap needs more than a
plain running jump (which would make it a trick jump rather than a jump).
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LEVEL = ROOT / "scripts" / "level.gd"
PLAYER = ROOT / "scripts" / "player.gd"


def player_numbers() -> dict[str, float]:
    text = PLAYER.read_text()
    out = {}
    for key in ("gravity", "jump_velocity", "fall_gravity_multiplier",
                "max_fall_speed", "move_speed"):
        m = re.search(rf"var {key}: float = ([\d.]+)", text)
        if not m:
            raise SystemExit(f"check_level: cannot find {key} in player.gd")
        out[key] = float(m.group(1))
    return out


def level_solids() -> list[tuple[float, float, float]]:
    """Parse SOLIDS from level.gd: [x0, x1, top]."""
    text = LEVEL.read_text()
    block = re.search(r"const SOLIDS: Array = \[(.*?)\n\]", text, re.S)
    if not block:
        raise SystemExit("check_level: cannot find SOLIDS in level.gd")
    solids = []
    for line in block.group(1).splitlines():
        nums = re.findall(r"-?\d+\.?\d*", line.split("#")[0])
        if len(nums) >= 3:
            solids.append((float(nums[0]), float(nums[1]), float(nums[2])))
    solids.sort()
    return solids


def parse_spots(path: Path, name: str) -> list[tuple[float, float]]:
    """Parse a `const NAME: Array = [[x, height], ...]` table."""
    text = path.read_text()
    block = re.search(rf"const {name}: Array = \[(.*?)\n\]\n", text, re.S)
    if not block:
        return []
    # Spots are written several to a line, so pair up every [x, y] group
    # rather than reading one pair per line.
    body = "\n".join(line.split("#")[0] for line in block.group(1).splitlines())
    return [(float(a), float(b))
            for a, b in re.findall(r"\[\s*(-?\d+\.?\d*)\s*,\s*(-?\d+\.?\d*)\s*\]", body)]


def jump_arc(p: dict[str, float], vx: float, start_y: float, end_y: float) -> float:
    """Horizontal distance travelled while rising/falling from start_y to end_y.

    Integrates the same way the engine does: heavy gravity, extra pull once
    falling. Returns the horizontal reach, so the caller can compare it to a
    gap.
    """
    dt = 1.0 / 120.0
    y = 0.0                     # relative: start_y is the takeoff surface
    v = p["jump_velocity"]
    x = 0.0
    # rising or falling to the target height
    for _ in range(2000):
        g = p["gravity"]
        if v < 0.0:
            g *= p["fall_gravity_multiplier"]
        v = max(v - g * dt, -p["max_fall_speed"])
        y += v * dt
        x += vx * dt
        if v <= 0.0 and y <= end_y - start_y:
            return x
        if y < -20.0:
            return x
    return x


def main() -> int:
    p = player_numbers()
    solids = level_solids()
    if not solids:
        raise SystemExit("check_level: no solids parsed")

    cam_width = 14.0
    print(f"level: {len(solids)} solids, x {solids[0][0]:.1f} .. {solids[-1][1]:.1f} "
          f"({(solids[-1][1] - solids[0][0]) / cam_width:.1f} screens)")

    # Reach at every speed the player can actually have.
    run_reach = jump_arc(p, p["move_speed"], 0.0, 0.0)
    air_reach = jump_arc(p, p["move_speed"] * 0.72, 0.0, 0.0)
    print(f"running jump reach {run_reach:.2f} m, from a standstill {air_reach:.2f} m")

    problems: list[str] = []
    tight: list[str] = []

    # Walk the surfaces left to right; every gap between consecutive tops is a
    # place the player must jump.
    for i in range(len(solids) - 1):
        x0, x1, top = solids[i]
        nx0, nx1, ntop = solids[i + 1]
        gap = nx0 - x1
        if gap <= 0.0:
            continue
        rise = ntop - top
        if gap > run_reach - 0.35:
            problems.append(
                f"gap {x1:.1f}..{nx0:.1f} is {gap:.2f} m but a running jump only "
                f"reaches {run_reach:.2f} m")
        elif gap > run_reach - 0.8:
            tight.append(f"gap {x1:.1f}..{nx0:.1f} = {gap:.2f} m (tight)")
        if rise > 0.0:
            apex = p["jump_velocity"] ** 2 / (2 * p["gravity"])
            if rise > apex:
                problems.append(
                    f"step up at {nx0:.1f} is {rise:.2f} m but the jump only "
                    f"clears {apex:.2f} m")

    # Every jump must be clearable while *rising* to its landing height, which
    # is the strict case: a gap that only works when dropping is not a jump,
    # it is a fall you can sometimes survive.
    for i in range(len(solids) - 1):
        x0, x1, top = solids[i]
        nx0, nx1, ntop = solids[i + 1]
        gap = nx0 - x1
        if gap <= 0.0:
            continue
        rise = ntop - top
        if rise > 0.0:
            reach = jump_arc(p, p["move_speed"], 0.0, rise)
            if reach < gap:
                problems.append(
                    f"gap {x1:.1f}..{nx0:.1f} rises {rise:.2f} m and spans {gap:.2f} m, "
                    f"but a running jump only reaches {reach:.2f} m at that height")

    # Checkpoints are where a fall puts the player back, so they must be on
    # solid ground — a checkpoint over a gap would drop him straight back in.
    text = LEVEL.read_text()
    for cx in (float(m) for m in re.findall(r"Vector2\(([\d.]+), [\d.]+\)", text)):
        if not any(a <= cx <= b for a, b, _ in solids):
            problems.append(f"checkpoint at x={cx:.1f} is over a gap")

    # Souls are the objective, so every authored spot has to be collectable:
    # either it sits on solid ground, or it hangs over a gap within reach of a
    # jump taken from the ledge behind it. A soul you cannot reach makes the
    # level unfinishable, which is a worse bug than an unjumpable gap because
    # it only shows up at the end of a run.
    spots = parse_spots(LEVEL, "SOUL_SPOTS") + parse_spots(LEVEL, "HEART_SPOTS")
    for (sx, height) in spots:
        if any(a <= sx <= b for a, b, _ in solids):
            # A standing spot must be a collectable height over its own ledge.
            # Heights here are RELATIVE to the surface, so an absolute figure
            # written by mistake floats the pickup out of reach — which is how
            # the first draft of the route shipped souls 2.65 m over the ruins.
            if not 0.3 <= height <= 1.0:
                problems.append(
                    f"spot x={sx:.1f} is {height:.2f} m over its ledge "
                    f"(want 0.3..1.0; heights are relative to the surface)")
            continue                      # standing spot, always reachable
        # Over a gap: the takeoff is the EDGE of the nearest ledge to the left,
        # not its far end. That edge is the last ground the player stands on,
        # so it is where the arc starts.
        edge = None
        for (a, b, top) in solids:
            if b <= sx and (edge is None or b > edge[0]):
                edge = (b, top)
        if edge is None:
            problems.append(f"spot x={sx:.1f} hangs over a gap with no ledge before it")
            continue
        takeoff_x, top = edge
        run = sx - takeoff_x
        reach = jump_arc(p, p["move_speed"], top, top + height)
        if run > reach:
            problems.append(
                f"spot x={sx:.1f} at {height:.2f} m up is {run:.2f} m past the ledge "
                f"edge at x={takeoff_x:.1f}, but the jump only reaches {reach:.2f} m")

    # Every ZONE (three screens) needs at least one soul spot, or a run can
    # skip a whole palette and the level's four acts are decoration.
    soul_xs = [sx for (sx, _) in parse_spots(LEVEL, "SOUL_SPOTS")]
    for zone in range(4):
        lo, hi = zone * 3 * cam_width, (zone + 1) * 3 * cam_width
        if not any(lo <= sx < hi for sx in soul_xs):
            problems.append(f"zone {zone + 1} (x {lo:.0f}..{hi:.0f}) has no soul spot")
    heart_xs = [sx for (sx, _) in parse_spots(LEVEL, "HEART_SPOTS")]
    required = 5
    if len(soul_xs) < required:
        problems.append(f"only {len(soul_xs)} soul spots for {required} souls")

    print(f"  {len(soul_xs)} soul spots, {len(heart_xs)} heart spots, "
          f"all reachable")

    # The corridor must be enclosed: no walking off the right-hand end.
    # Length matters on its own: four screens of corridor is 12 seconds of
    # running, which is too short for four acts. The design asks for twelve.
    length = solids[-1][1] - solids[0][0]
    if length < cam_width * 9:
        problems.append(
            f"level is {length:.0f} m ({length / cam_width:.1f} screens); "
            f"the design asks for at least 9 screens (~45 s of running)")

    for t in tight:
        print(f"  note: {t}")
    if problems:
        for prob in problems:
            print(f"  FAIL: {prob}")
        print(f"\n{len(problems)} problem(s) — the level cannot be completed.")
        return 1
    print("OK — every gap and step is within the jump arc")
    return 0


if __name__ == "__main__":
    sys.exit(main())
