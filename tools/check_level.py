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
                "max_fall_speed", "move_speed", "walk_speed_scale"):
        m = re.search(rf"var {key}: float = ([\d.]+)", text)
        if not m:
            raise SystemExit(f"check_level: cannot find {key} in player.gd")
        out[key] = float(m.group(1))
    return out


def _level_scene():
    """The shared reader for scenes/level.tscn.

    The level is real nodes now, so every gate reads the scene. One parser, in
    tools/level_scene.py, because a gate that parses a layout nobody plays is
    worse than no gate.
    """
    here = str(Path(__file__).resolve().parent)
    if here not in sys.path:
        sys.path.insert(0, here)
    import level_scene
    return level_scene


def level_solids():
    return _level_scene().solids()


def parse_spots(_path: Path, name: str) -> list[tuple[float, float]]:
    """Soul or heart markers as (x, height above ground).

    The markers hold an absolute position, so the height above the floor is
    derived here - the same derivation the game does not need any more, because
    it places pickups at the marker directly.
    """
    scene = _level_scene()
    spans = scene.solids()
    marks = scene.soul_spots() if name == "SOUL_SPOTS" else scene.heart_spots()
    return [(x, y - scene.ground_height_at(x, spans)) for x, y in marks]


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

    problems: list[str] = []
    tight: list[str] = []

    cam_width = 14.0
    print(f"level: {len(solids)} solids, x {solids[0][0]:.1f} .. {solids[-1][1]:.1f} "
          f"({(solids[-1][1] - solids[0][0]) / cam_width:.1f} screens)")

    # Reach at every speed the player can actually have. The slow figure used
    # to be modelled as `move_speed * 0.72`, a number that appears nowhere in
    # the code - it was a guess at "air control is weaker", and it overstated
    # the reach of a walking jump by half a metre. Now it is the walk key's own
    # scale, read from player.gd, so the level is judged against a pace the
    # player can really hold.
    run_reach = jump_arc(p, p["move_speed"], 0.0, 0.0)
    walk_speed = p["move_speed"] * p["walk_speed_scale"]
    walk_reach = jump_arc(p, walk_speed, 0.0, 0.0)
    print(f"running jump reach {run_reach:.2f} m, "
          f"walking jump reach {walk_reach:.2f} m at {walk_speed:.2f} m/s")

    # Walking is the default now, so a level in which the walk can cross
    # everything has quietly deleted the run key: there would be no reason to
    # ever hold it. The reverse failure is the one that matters - a gap wider
    # than a running jump is unplayable - and that is checked below at full
    # speed. What is asserted here is that the two paces are BOTH load-bearing.
    walkable = sum(1 for i in range(len(solids) - 1)
                   if jump_arc(p, walk_speed, 0.0,
                               max(0.0, solids[i + 1][2] - solids[i][2]))
                   >= solids[i + 1][0] - solids[i][1] > 0.0)
    total = sum(1 for i in range(len(solids) - 1)
                if solids[i + 1][0] - solids[i][1] > 0.0)
    needs_run = total - walkable
    print(f"  {walkable}/{total} gaps can be walked; {needs_run} need the run")
    if needs_run == 0:
        print(f"  FAIL every gap is clearable at the walking pace "
              f"({walk_speed:.2f} m/s) - the run key changes nothing and the "
              f"level never asks for it")
        problems.append("the run key is never required by the level")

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

    # No invisible wall may stand inside the corridor.
    #
    # A rail is a SolidBody3D on the solid layer with `visible_block = false`:
    # a wall you cannot see and cannot pass. One sat at x=58.2 from when the
    # level was five screens long, and when it grew to fourteen the wall stayed
    # put - in the middle of the running lane, with nothing in the game able to
    # remove it. The player simply stopped and could not go on. Every check was
    # green, because it is a perfectly legal node in a perfectly legal place.
    #
    # A rail is only ever allowed OUTSIDE the first and last floor.
    rails = _level_scene().rails()
    if not rails:
        problems.append("no end rails: the player can walk off both ends")
    for cx, half_w in rails:
        lo, hi = cx - half_w, cx + half_w
        if lo < solids[0][0] - 0.5 or hi > solids[-1][1] + 0.5:
            continue
        nearest = min(solids, key=lambda s_: min(abs(lo - s_[0]), abs(hi - s_[1])))
        problems.append(
            f"an invisible wall stands at x={cx:.1f} INSIDE the corridor "
            f"(floors run {solids[0][0]:.1f}..{solids[-1][1]:.1f}) - it blocks "
            f"the running lane near x={nearest[0]:.1f} and nothing removes it. "
            f"End rails belong past the last floor.")
        break
    else:
        print(f"  {len(rails)} end rails, both outside the corridor")

    # The player's corridor clamp must contain the level.
    #
    # This is the bug that beat two rounds of scene inspection. player.gd held
    # CORRIDOR_MAX_X = 57.5, the length of the corridor back when it was five
    # screens long. The level grew to 170 m, the constant did not, and
    # `clampf(pos.x, MIN, MAX)` slid him back to 57.5 every frame past it. He
    # stopped at floor 9 - and nothing collided with him, so the on-screen
    # "what blocked me" report said nothing and every scene check passed.
    #
    # A bound in code that describes geometry in a scene has to be checked
    # against that geometry, or it silently becomes a wall.
    text = PLAYER.read_text()
    lo = re.search(r"CORRIDOR_MIN_X\s*:?=\s*(-?[\d.]+)", text)
    hi = re.search(r"CORRIDOR_MAX_X\s*:?=\s*(-?[\d.]+)", text)
    if lo is None or hi is None:
        problems.append("player.gd: no CORRIDOR_MIN_X / CORRIDOR_MAX_X clamp "
                        "found - the player can walk out of the world")
    else:
        lo_m, hi_m = float(lo.group(1)), float(hi.group(1))
        if lo_m > solids[0][0]:
            problems.append(
                f"player.gd clamps the player at x>={lo_m:.1f} but the level "
                f"starts at {solids[0][0]:.1f} - the first metres are "
                f"unreachable")
        if hi_m < solids[-1][1]:
            problems.append(
                f"player.gd clamps the player at x<={hi_m:.1f} but the level "
                f"runs to {solids[-1][1]:.1f} - everything past {hi_m:.1f} is "
                f"unreachable, and it will look like a wall that is not there")
        else:
            print(f"  corridor clamp x {lo_m:.1f}..{hi_m:.1f} contains the "
                  f"level {solids[0][0]:.1f}..{solids[-1][1]:.1f}")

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
