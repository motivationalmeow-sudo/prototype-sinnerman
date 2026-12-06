#!/usr/bin/env python3
"""Prove the player is fully visible, using the real camera and the real slab.

The character was reported as "not totally visible": his legs and feet were cut
off. The cause was depth, not art or framing. The camera is 17 m back and tilted
8 degrees down, so it sees the TOP of the floor slab; any slab depth that lies
in front of the character projects BELOW his feet on screen and paints over his
shins. Nothing in the sprite data was wrong, and no amount of moving the anchor
would have fixed it.

The rule this gate enforces: every bit of visible floor must sit at or behind
the play plane, so the character's own feet are the front-most thing on screen.

    python3 tools/check_lighting.py   <- decor out of the halos
    python3 tools/check_visibility.py <- floor behind the character

Exit code 1 if any visible geometry can be drawn over the player.
"""

from __future__ import annotations

import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LEVEL = ROOT / "scripts" / "level.gd"
LEVEL_SCENE = ROOT / "scenes" / "level.tscn"
RIG = ROOT / "scripts" / "camera_rig.gd"
PLAYER = ROOT / "scripts" / "player.gd"
PLAYER_SCENE = ROOT / "scenes" / "player.tscn"

SCREEN_W, SCREEN_H = 1152, 648


def number(text: str, pattern: str, what: str) -> float:
    m = re.search(pattern, text)
    if not m:
        raise SystemExit(f"check_visibility: cannot find {what}")
    return float(m.group(1))


class Camera:
    """Mirrors scenes/main.tscn: 8 deg down, looking along -Z from +Z."""

    def __init__(self, eye_height: float, distance: float,
                 pitch_deg: float, fov_deg: float) -> None:
        p = math.radians(pitch_deg)
        self.pitch_deg = pitch_deg
        self.eye = (0.0, eye_height, distance)
        # Camera basis from the scene's serialised transform (rows, then read
        # as columns): camera up leans BACK towards the camera, up.z = -sin p,
        # so up and forward stay exactly orthogonal.
        self.up = (0.0, math.cos(p), -math.sin(p))
        self.fwd = (0.0, -math.sin(p), -math.cos(p))
        self.focal = (SCREEN_H / 2.0) / math.tan(math.radians(fov_deg) / 2.0)

    def screen_y(self, y: float, z: float) -> float:
        """Screen Y of a world point at the camera's X."""
        d = (0.0 - self.eye[0], y - self.eye[1], z - self.eye[2])
        forward = sum(a * b for a, b in zip(d, self.fwd))
        up = sum(a * b for a, b in zip(d, self.up))
        return SCREEN_H / 2.0 - self.focal * up / forward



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

def art_px() -> float:
    """Half the idle sheet's cell height, in cell pixels."""
    meta = json.loads((ROOT / "assets" / "sprites" / "character" / "idle.json")
                      .read_text())
    return float(meta["cell_height"]) * 0.5


def sprite_half_height(cell_half_px: float, body_height: float) -> float:
    """World metres from the sprite's origin to its top/bottom edge.

    Derived the same way player.gd derives it: one shared reference measured
    from the idle sheet's BODY height, and the clip's own importer scale.
    """
    meta = json.loads((ROOT / "assets" / "sprites" / "character" / "idle.json")
                      .read_text())
    mpp = body_height / (float(meta["body_height_px"]) * float(meta["scale"]))
    return cell_half_px * mpp


def main() -> int:
    level = LEVEL.read_text()
    rig = RIG.read_text()
    player = PLAYER.read_text()
    scene = PLAYER_SCENE.read_text()

    play_z = const_value(level, "PLAY_Z")
    slab_size_z = number(level, r"const SLAB_SIZE_Z: float = ([-\d.]+)", "SLAB_SIZE_Z")
    slab_depth = number(level, r"const SLAB_DEPTH: float = ([-\d.]+)", "SLAB_DEPTH")

    cam = Camera(
        eye_height=number(rig, r"var eye_height: float = ([\d.]+)", "eye_height"),
        distance=number(rig, r"var distance: float = ([\d.]+)", "distance"),
        pitch_deg=number(rig, r"var pitch_degrees: float = ([\d.]+)", "pitch_degrees"),
        fov_deg=number(rig, r"var fov: float = ([\d.]+)", "fov"),
    )
    body_height = number(player, r"var character_height: float = ([\d.]+)", "character_height")
    capsule_radius = number(scene, r"radius = ([\d.]+)", "capsule radius")

    # Read the offset the level actually applies, and evaluate it, rather than
    # restating the rule here: a check that recomputes the invariant instead of
    # reading it cannot fail, and this one silently passed a regression.
    # Read the offset the blocks ACTUALLY carry in the scene, not a formula
    # recomputed here: a check that restates the invariant can never fail.
    scene_text = LEVEL_SCENE.read_text()
    offsets = [float(v) for v in
               re.findall(r"visual_offset_z = ([-\d.]+)", scene_text)]
    if not offsets:
        raise SystemExit("check_visibility: no Floor block sets visual_offset_z "
                         "in scenes/level.tscn")
    if len(set(offsets)) != 1:
        raise SystemExit(f"check_visibility: floors disagree on visual_offset_z: "
                         f"{sorted(set(offsets))}")
    offset = offsets[0]
    visual_front = offset + slab_size_z / 2.0
    overshoot = visual_front - play_z

    # THE SPRITE IS A TILTED BILLBOARD, so his boots are NOT at the node origin.
    #
    # This is the term that made this check useless for two rounds. It compared
    # the slab's front face against the node's Z and the node's Y, and both were
    # satisfied - while the actual boots hung `half * sin(pitch)` metres TOWARD
    # the camera and `half * (1 - cos(pitch))` metres BELOW the origin, because a
    # Sprite3D with `billboard = 1` stands perpendicular to the camera, not to
    # the floor. At 8 deg and a 2.24 m sprite that is 0.156 m forward and 0.022 m
    # down, which put the boots behind the slab's front face: a flat cut just
    # below the knee, exactly what was reported.
    #
    # So the feet are projected from where the BILLBOARD puts them, not from the
    # node. The sprite's own height comes from the idle sheet, whose ground row
    # is what `sprite_offset_y()` aligns.
    sprite_half = sprite_half_height(art_px(), body_height)
    tilt = math.radians(cam.pitch_deg)
    feet_z = play_z - sprite_half * math.sin(tilt)
    feet_world_y = -sprite_half * (1.0 - math.cos(tilt))

    feet_y = cam.screen_y(feet_world_y, feet_z)
    head_y = cam.screen_y(feet_world_y + body_height, feet_z)
    height_px = feet_y - head_y

    # Anything of the visible slab nearer the camera than the BOOTS is drawn
    # over the character. Its front face spans the full slab height, so measure
    # the worst case: the top edge of the front face.
    covered_px = max(0.0, cam.screen_y(0.0, visual_front) - feet_y)

    print(f"check_visibility: camera {rig and 'eye '}"
          f"{cam.eye[1]:.1f} m up, {cam.eye[2]:.1f} m back, "
          f"pitch {math.degrees(math.atan2(cam.fwd[1], -cam.fwd[2])):.0f} deg")
    print(f"  play plane z = {play_z:+.2f}, visible slab front z = {visual_front:+.2f} "
          f"({slab_size_z:.2f} m deep, collision {slab_depth:.2f} m deep)")
    print(f"  character: {height_px:.1f} px tall (feet y {feet_y:.1f}, head y {head_y:.1f})")
    print(f"  floor drawn over him: {covered_px:.1f} px "
          f"({100.0 * covered_px / max(1.0, height_px):.1f}% of his height)")

    problems = []
    if overshoot > 1e-6:
        problems.append(
            f"visible slab reaches {overshoot:.2f} m in front of the play plane - "
            f"it will draw over the player's legs")
    if covered_px > 0.5:
        problems.append(f"{covered_px:.1f} px of floor is drawn over the character")
    if capsule_radius > slab_depth / 2.0:
        problems.append(
            f"capsule radius {capsule_radius:.2f} m exceeds half the collider depth "
            f"({slab_depth / 2.0:.2f} m) - he can stand half off the floor")

    for line in problems:
        print(f"  FAIL {line}")
    if problems:
        return 1
    print("check_visibility: nothing is drawn in front of the player")
    return 0


if __name__ == "__main__":
    sys.exit(main())
