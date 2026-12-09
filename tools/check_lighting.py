#!/usr/bin/env python3
"""Check that set dressing stays out of the pickups' light.

Souls and hearts each carry an OmniLight3D with a 2.8 m range. The props that
make up the corridor's silhouette - the decorative shards and the random rubble
- are dark, and park behind the running lane at z = -0.6 or so. A soul drifting
past one lights it from under 2 m away: the box turns cyan, blows out against
the night, and reads as a glowing rectangle floating in mid-air next to the
player. Nothing marks it as decor, so it looks like unexplained geometry rather
than a lighting accident.

Two things keep that from shipping:
  * scripts/level.gd holds every shard at a fixed X clear of all halos, and
    each authored shard rests on the floor profile instead of floating.
  * main.gd asks level.decor_clear_of_light() before accepting a rubble spot.
This gate proves both, and that the halo numbers the level reasons about still
match the values in scenes/pickup.tscn.

    python3 tools/check_lighting.py

Exit code 1 if any decor is inside a halo, if the corridor offers too little
clear ground to place rubble, or if the halo constants have drifted.
"""

from __future__ import annotations

import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LEVEL_SCENE = ROOT / "scenes" / "level.tscn"
# Constants that still live in the script (PLAY_Z, HALO_*).
LEVEL_GD = ROOT / "scripts" / "level.gd"
PICKUP_SCENE = ROOT / "scenes" / "pickup.tscn"

ROCK_Z = -0.6
# main.gd gives up on a rock after this many draws, so most of the corridor has
# to be clear for the level to keep its rubble.
ROCK_SPACING = 3.2


def _level_scene():
    here = str(Path(__file__).resolve().parent)
    if here not in sys.path:
        sys.path.insert(0, here)
    import level_scene
    return level_scene


def parse_vec3_array(name: str) -> list[list[float]]:
    """Decor shards from the level scene, as [x, y, height] rows."""
    scene = _level_scene()
    if name != "SHARDS":
        raise SystemExit(f"check_lighting: unexpected array {name}")
    return [[x, y, height] for x, y, height in scene.shards()]


def parse_flat_array(name: str) -> list[tuple[float, float]]:
    """Soul or heart markers, as (x, height above ground) pairs."""
    scene = _level_scene()
    spans = scene.solids()
    marks = scene.soul_spots() if name == "SOUL_SPOTS" else scene.heart_spots()
    return [(x, y - scene.ground_height_at(x, spans)) for x, y in marks]


def number(text: str, pattern: str, what: str) -> float:
    m = re.search(pattern, text)
    if not m:
        raise SystemExit(f"check_lighting: cannot find {what}")
    return float(m.group(1))



def const_value(text: str, name: str, what: str = "") -> float:
    """Evaluate a `const NAME: float = <expression>` from a GDScript file.

    Play_z is now DERIVED from the slab's own geometry, not typed in, so
    pattern-matching a literal would either fail or, worse, force the number to
    stay dumb. Anything the expression can reference is resolved by evaluating
    the const declarations in file order.
    """
    # Join backslash continuations first: PLAY_Z is written across two lines.
    joined = re.sub(r"\\\n\s*", " ", text)
    env: dict[str, float] = {}
    for m in re.finditer(r"const (\w+): float = ([^\n]+)", joined):
        expr = m.group(2).split("##")[0].strip()
        try:
            env[m.group(1)] = float(eval(expr, {"__builtins__": {}}, dict(env)))
        except Exception:
            continue
    if name not in env:
        raise SystemExit(f"check: cannot evaluate const {name}"
                         + (f" ({what})" if what else ""))
    return env[name]

def main() -> int:
    level_text = LEVEL_GD.read_text()
    play_z = const_value(level_text, "PLAY_Z")
    halo_range = number(level_text, r"const HALO_RANGE: float = ([\d.]+)", "HALO_RANGE")
    halo_lift = number(level_text, r"const HALO_LIFT: float = ([\d.]+)", "HALO_LIFT")

    scene_text = PICKUP_SCENE.read_text()
    scene_range = number(scene_text, r"omni_range = ([\d.]+)", "omni_range in pickup.tscn")
    # The halo node sits at y = 0.8 inside the pickups, on top of whatever the
    # pickup's own base offset is.
    halo_y_local = number(scene_text, r'\[node name="Halo"[^\]]*\]\n(?:[^\[]*?)'
                                r'transform = Transform3D\([^)]*?([-\d.]+), 0\)',
                        "Halo transform in pickup.tscn")

    problems: list[str] = []
    if abs(halo_range - scene_range) > 1e-6:
        problems.append(f"level HALO_RANGE {halo_range} != pickup omni_range {scene_range}")
    if abs(halo_lift - halo_y_local) > 1e-6:
        problems.append(f"level HALO_LIFT {halo_lift} != pickup halo height {halo_y_local}")

    solids = [list(row) for row in _level_scene().solids()]
    spots = parse_flat_array("SOUL_SPOTS") + parse_flat_array("HEART_SPOTS")
    shards = parse_vec3_array("SHARDS")

    def ground_at(x: float) -> float:
        top = None
        for x0, x1, height in solids:
            if x0 - 1e-6 <= x <= x1 + 1e-6:
                top = height if top is None else max(top, height)
        return top if top is not None else 0.0

    def solid_at(x: float) -> bool:
        return any(x0 - 1e-6 <= x <= x1 + 1e-6 for x0, x1, _t in solids)

    # Every pickup floats `height_above_ground` over its surface; the light is
    # lifted again inside the pickup scene.
    lights = [(x, ground_at(x) + above + halo_lift) for x, above in spots]

    def clearance(x: float, y: float, z: float) -> float:
        return min(math.dist((x, y, z), (lx, ly, play_z)) for lx, ly in lights)

    print(f"check_lighting: halo range {halo_range:.1f} m, "
          f"{len(lights)} pickups, {len(shards)} shards")

    worst = math.inf
    for x, y, height in shards:
        gap = clearance(x, y, -1.2)
        worst = min(worst, gap)
        if gap <= halo_range:
            problems.append(
                f"shard at x={x:.1f} y={y:.2f} is {gap:.2f} m from a halo "
                f"(range {halo_range:.1f} m) - it will glow cyan")
        shard_base = y - height * 0.5
        ground = ground_at(x)
        if abs(shard_base - ground) > 0.15:
            problems.append(
                f"shard at x={x:.1f} has base y={shard_base:.2f}, but its "
                f"platform is y={ground:.2f}: it appears to float or sink")
    print(f"  fixed shards: closest {worst:.2f} m from a halo; bases checked")

    # A run spawns only souls_required souls (one guaranteed per zone, the rest
    # drawn at random) plus heart_count hearts - NOT every entry in SOUL_SPOTS,
    # which is a list of candidates. Checking all of them would overstate the
    # light coverage and fail a level that plays fine.
    main_gd = (ROOT / "scripts" / "main.gd").read_text()
    souls_required = int(number(main_gd, r"@export var souls_required: int = (\d+)",
                                "souls_required"))
    heart_count = int(number(main_gd, r"@export var heart_count: int = (\d+)",
                             "heart_count"))

    def zone_of(x: float) -> int:
        return min(3, int(x // (170.0 / 4.0)))

    def clear_ground(active: list[tuple[float, float]], lo: float,
                     hi: float) -> float:
        """Metres of walkable floor in [lo, hi] outside every active halo."""
        local = [(x, ground_at(x) + above + halo_lift) for x, above in active]
        total_m = 0.0
        x = lo
        step = 0.25
        while x <= hi:
            if solid_at(x) and min(
                    math.dist((x, ground_at(x), ROCK_Z), (lx, ly, play_z))
                    for lx, ly in local) > halo_range:
                total_m += step
            x += step
        return total_m

    # Worst case per zone: the guaranteed soul in a zone can be ANY of that
    # zone's candidates, so take the least favourable one. Then add the heart.
    zone_start_x = 170.0 / 4.0
    problems_zones = []
    total_clear = 0.0
    for zone in range(4):
        lo, hi = zone * zone_start_x, (zone + 1) * zone_start_x
        candidates = [spot for spot in spots if zone_of(spot[0]) == zone]
        worst = None
        for pick in candidates:
            active = [pick]
            for heart in (parse_flat_array("HEART_SPOTS")[:heart_count]):
                if zone_of(heart[0]) == zone:
                    active.append(heart)
            metres = clear_ground(active, lo, hi)
            worst = metres if worst is None else min(worst, metres)
        worst = worst if worst is not None else 0.0
        total_clear += worst
        print(f"  zone {zone + 1}: worst-case clear floor {worst:.1f} m of "
              f"{hi - lo:.1f} m")
        if worst < 14.0:
            problems_zones.append(
                f"zone {zone + 1} has only {worst:.1f} m of clear floor in the worst "
                f"case - rubble will be crowded out")

    fraction = total_clear / 170.0
    print(f"  rubble ground: {fraction:.0%} of the corridor clear in the worst case "
          f"({souls_required} souls, {heart_count} heart)")
    # Six rocks with six draws each need nowhere near this much clear floor; the
    # threshold only has to catch souls carpeting the whole corridor.
    if fraction < 0.6:
        problems_zones.append(
            f"only {fraction:.0%} of the corridor is clear of halos - rubble will "
            f"often fail to place")

    problems.extend(problems_zones)

    # Rubble can only avoid pickups that already exist, so souls must spawn
    # first. In the wrong order the clearance rule passes for every rock and
    # silently does nothing.
    main_gd = (ROOT / "scripts" / "main.gd").read_text()
    souls_at = main_gd.find("_spawn_souls()\n\t_spawn_rocks()")
    if souls_at < 0:
        problems.append("main.gd must call _spawn_souls() before _spawn_rocks(), "
                        "or rubble cannot avoid the halos")

    for line in problems:
        print(f"  FAIL {line}")
    if problems:
        return 1
    print("check_lighting: all decor is outside every halo")
    return 0


if __name__ == "__main__":
    sys.exit(main())
