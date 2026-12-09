#!/usr/bin/env python3
"""Check that the corridor has landmarks, and that they are actually SEEN.

The corridor is 170 m of dark rock with one 200 m backdrop plate. Every screen
looked like every other screen because nothing in the NEAR FIELD ever changed -
there was nothing to navigate by, and the level's own docstring promised four
palette zones that only existed in the backdrop, far behind the fog.

Landmarks fix that, but "a landmark exists in the scene file" proves nothing:
a monolith 40 m behind the player is 40 m behind the player. So this gate
projects each one through the real camera and asks whether it is on screen at
the moment the player passes it, using the same Camera class the visibility gate
uses - one camera model, not two.

It asserts:

  1. every zone has at least one landmark, so no stretch of corridor is bare;
  2. every landmark clears the running lane in depth (z <= -3.4), so it can
     never be drawn over the player, and stays outside the souls' 2.8 m halo;
  3. at the player's own x, the landmark's top projects ABOVE the horizon and
     INSIDE the frame - a silhouette he can see, not a speck at the edge;
  4. its BASE runs BELOW the corridor floor. A landmark whose base stops at
     y = 0 ends in mid-air against the night and reads as a floating slab,
     which is exactly how the first pass looked: the mid backdrop plate's
     bottom edge is at screen y 322 and the near floor at 487, so there are
     165 px of empty night for a base to hang in;
  5. the landmarks differ in height, so they read as different places rather
     than one repeated prop.

    python3 tools/check_landmarks.py

Exit code 1 if any zone is bare, any landmark intrudes, or any is invisible
from the ground it stands beside.
"""

from __future__ import annotations

import math
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from check_visibility import SCREEN_H, SCREEN_W, Camera, pitch_degrees  # noqa: E402
from level_scene import LEVEL_SCENE  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
LEVEL_GD = ROOT / "scripts" / "level.gd"

## Nothing may stand nearer the camera than this. -1.2 is the shard band; the
## lane is at +0.45..+1.04, and a soul's halo reaches 2.8 m.
MIN_DEPTH = -3.4
## Landmarks live in four zones of three screens, so a zone is this wide.
SCREEN_WIDTH_M = 14.0
SCREENS_PER_ZONE = 3


def landmarks() -> list[dict]:
    """Every MeshInstance3D under the scene's Landmarks node."""
    text = LEVEL_SCENE.read_text()
    out: list[dict] = []
    for m in re.finditer(
            r'\[node name="(\w+)" type="MeshInstance3D" parent="Landmarks"\]\n'
            r'position = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)\n'
            r'(?:rotation = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)\n)?'
            r'mesh = SubResource\("(\w+)"\)', text):
        name, x, y, z, rx, ry, rz, mesh = m.groups()
        size = re.search(rf'\[sub_resource type="BoxMesh" id="{mesh}"\]\n'
                         rf'size = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)',
                         text)
        if size is None:
            continue
        w, h, d = (float(v) for v in size.groups())
        out.append({"name": name, "x": float(x), "y": float(y), "z": float(z),
                    "rx": float(rx or 0), "ry": float(ry or 0),
                    "rz": float(rz or 0), "w": w, "h": h, "d": d,
                    "mesh": mesh})
    return out


def absf_ok(other_top: float, base: float) -> bool:
    """Is `base` resting on something whose top is at `other_top`?

    A tenth of a metre, not "about right": the first arch had posts topping out
    at 1.55 and a beam based at 0.30 - a whole metre of clear air - and a loose
    tolerance would have called that an arch. Composed geometry has to actually
    touch.
    """
    return -0.15 <= (base - other_top) <= 0.15


def bounds_xy(it: dict) -> tuple[float, float]:
    """Axis-aligned X/Y extents of a box after its authored Z lean."""
    c, s = abs(math.cos(it["rz"])), abs(math.sin(it["rz"]))
    return (c * it["w"] + s * it["h"],
            s * it["w"] + c * it["h"])


def zone_of(x: float) -> int:
    return min(3, int(x // (SCREEN_WIDTH_M * SCREENS_PER_ZONE)))


def main() -> int:
    problems: list[str] = []
    items = landmarks()
    if not items:
        print("FAIL scenes/level.tscn has no nodes under Landmarks - the "
              "corridor is bare again")
        return 1

    # The fov comes from the camera, not from a literal. When it was 26 the
    # spawn band sat off the edge of the frame; a gate that hard-codes the
    # number cannot notice the frame changing under it.
    rig = (ROOT / "scripts" / "camera_rig.gd").read_text()
    fov = float(re.search(r"@export var fov: float = ([\d.]+)", rig).group(1))
    cam = Camera(eye_height=4.2, distance=17.0,
                 pitch_deg=pitch_degrees(), fov_deg=fov)
    horizon = cam.screen_y(0.0, 0.0)

    zones_seen: dict[int, int] = {}
    heights: set[float] = set()
    for it in items:
        zone = zone_of(it["x"])
        zones_seen[zone] = zones_seen.get(zone, 0) + 1
        _w_bound, h_bound = bounds_xy(it)
        heights.add(h_bound)

        if it["z"] > MIN_DEPTH:
            problems.append(
                f"{it['name']} is at z {it['z']:+.1f}, inside the lane's own "
                f"depth (needs <= {MIN_DEPTH:+.1f}): it can be drawn over the "
                f"character, or lit by a soul's halo")

        top = it["y"] + h_bound * 0.5
        # On screen at the player's own x: the camera follows him, so his x is
        # the screen centre and the landmark is directly ahead of that.
        screen_top = cam.screen_y(top, it["z"])
        if screen_top < 0.0:
            problems.append(
                f"{it['name']} ({it['h']:.0f} m tall) is {it['z']:+.1f} m out "
                f"and its top projects {screen_top:+.0f} px - above the frame, "
                f"so the player sees a wall of rock, not a silhouette")
        elif screen_top > horizon:
            problems.append(
                f"{it['name']} top projects at {screen_top:.0f} px, BELOW the "
                f"horizon ({horizon:.0f} px): it never breaks the skyline and "
                f"reads as more floor")

    # Rooting rule, applied to the whole set at once because a piece may be
    # held up by ANOTHER piece: the arch's crossbeam sits on its two posts and
    # has every right to be off the floor, while a monolith stopping at y = 0
    # is a slab hanging in the 165 px of empty night between the mid backdrop
    # and the near floor.
    for it in items:
        w_bound, h_bound = bounds_xy(it)
        base = it["y"] - h_bound * 0.5
        if base < 0.0:
            continue                      # sunk below the floor: rooted
        supported = False
        for other in items:
            if other is it or other["name"] == it["name"]:
                continue
            other_w, other_h = bounds_xy(other)
            other_top = other["y"] + other_h * 0.5
            overlaps_x = (min(it["x"] + w_bound / 2, other["x"] + other_w / 2)
                          - max(it["x"] - w_bound / 2, other["x"] - other_w / 2))
            if overlaps_x > 0.0 and absf_ok(other_top, base):
                supported = True
                break
        if not supported:
            problems.append(
                f"{it['name']} has its base at y {base:+.2f} and nothing under "
                f"it: it stops above the corridor floor, so it ends in mid-air "
                f"against the night between the mid backdrop (screen 322) and "
                f"the near floor (487). Sink its base below 0 so it rises from "
                f"behind the floor, or rest it on another landmark")

    for zone in range(4):
        if not zones_seen.get(zone):
            problems.append(f"zone {zone} has no landmark: that stretch of "
                            f"corridor is indistinguishable from any other")

    if len(heights) < 3:
        problems.append(
            f"only {len(heights)} distinct landmark heights: repeated props read "
            f"as one place, not four")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1

    per_zone = "  ".join(f"zone{z}:{zones_seen.get(z, 0)}" for z in range(4))
    print(f"check_landmarks: {len(items)} landmarks, {len(heights)} distinct "
          f"heights, all silhouetted above the horizon ({per_zone})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
