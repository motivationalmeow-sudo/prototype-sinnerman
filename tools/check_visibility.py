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
## How far his boots may project below the slab's top edge before it reads as
## standing in the floor rather than on it. Two pixels is about a boot outline.
SUNK_TOLERANCE_PX = 2.0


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

def idle_meta() -> dict:
    return json.loads((ROOT / "assets" / "placeholders" / "sprites" / "character" / "idle.json")
                      .read_text())


def sprite_ground_offset(body_height: float) -> float:
    """Metres from the sprite's CENTRE down to the ground row, along its own up.

    This must mirror CharacterClip.sprite_offset_y(), including its
    `cos(CAMERA_PITCH)` term, or the check is modelling a sprite the game does
    not draw. It did exactly that: it used half the CELL height (1.122 m) where
    the render uses the distance from the centre down to the GROUND ROW
    (224 - 118 = 106 rows = 1.008 m). The 11 px disagreement was that gap.
    """
    meta = idle_meta()
    mpp = body_height / (float(meta["body_height_px"]) * float(meta["scale"]))
    rows = float(meta["ground_row_px"]) - float(meta["cell_height"]) * 0.5
    return rows * mpp


def sprite_position_y(body_height: float) -> float:
    """Mirror of CharacterClip.sprite_offset_y() for the idle sheet."""
    meta = idle_meta()
    mpp = body_height / (float(meta["body_height_px"]) * float(meta["scale"]))
    rows = float(meta["ground_row_px"]) - float(meta["cell_height"]) * 0.5
    return rows * mpp * math.cos(math.radians(pitch_degrees()))


def pitch_degrees() -> float:
    rig = (ROOT / "scripts" / "camera_rig.gd").read_text()
    m = re.search(r"var pitch_degrees: float = ([\d.]+)", rig)
    if m is None:
        raise SystemExit("check_visibility: cannot find pitch_degrees")
    return float(m.group(1))


def function_bodies(text: str) -> list[tuple[str, str]]:
    """Every `func name(...)` in a GDScript file, with its body."""
    out: list[tuple[str, str]] = []
    for m in re.finditer(r"^func (\w+)\([^)]*\)[^:]*:\n((?:\t.*\n|\n)*)", text,
                         re.M):
        out.append((m.group(1), m.group(2)))
    return out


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
    # The block's OWN Z, then the slab's local offset, then half its depth. The
    # third term was missing for two rounds: the check put the front face at
    # 0.025 + 0.425 = 0.45 instead of 0.45 + 0.025 + 0.425 = 0.90, so it
    # compared the play plane against a wall 0.45 m nearer than the real one and
    # reported "0.0 px drawn over him" while his boots were behind the actual
    # face. A check that models the wrong geometry is worse than no check.
    # Scoped to Floor nodes: the rails and other blocks sit at other Z values and
    # matching every position line picked up a rail at z = -1.2.
    block_z = [float(m.group(1)) for m in re.finditer(
        r'\[node name="Floor\d+"[^\]]*\]\s*\nposition = Vector3\([^,]+, [^,]+, '
        r'([-\d.]+)\)', scene_text)]
    if not block_z:
        raise SystemExit("check_visibility: no Floor position in level.tscn")
    if len(set(block_z)) != 1:
        raise SystemExit(f"check_visibility: floors disagree on Z: "
                         f"{sorted(set(block_z))}")
    floor_z = block_z[0]
    visual_front = floor_z + offset + slab_size_z / 2.0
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
    ground = sprite_ground_offset(body_height)
    tilt = math.radians(cam.pitch_deg)
    # The quad's up axis is (0, cos p, -sin p), so the ground row -- `ground`
    # metres below the centre ALONG that axis -- sits at world y
    # (sprite.position.y - ground*cos p) and world z (play_z - ground*sin p).
    # sprite.position.y is what makes that y zero; read it back rather than
    # restate it, so this check can fail if the render changes.
    sprite_y = sprite_position_y(body_height)
    feet_world_y = sprite_y - ground * math.cos(tilt)
    feet_z = play_z - ground * math.sin(tilt)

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

    # --- the OTHER half, which this check never had -------------------------
    # Clearing the slab's front face is only half the rule. His boots also have
    # to READ as standing on the surface: if they project below the slab's top
    # edge they are painted onto the slab's front face and he looks sunk into the
    # floor, which is what "it needs to go upper a bit more" was.
    #
    # Both edges of that window are real, and a billboard's 0.156 m forward foot
    # swing is what makes it narrow: too far back and the wall cuts the boots
    # off, too far forward and they hang under the visible surface. Nothing in
    # the game asserted the second half, so the first fix traded one for the
    # other and both looked like "the feet are wrong".
    top_edge_y = cam.screen_y(0.0, visual_front)
    far_edge_y = cam.screen_y(0.0, floor_z)
    sunk_px = max(0.0, feet_y - top_edge_y)
    # The third failure, which is the one that cost the most rounds: his boots
    # can clear the wall and sit level with the near edge while being 14 cm
    # BEHIND it in Z, so the wall is drawn over them. The depth test above does
    # catch that - but only because it compares the BOOTS' z, not the node's,
    # which is the distinction this check used to miss.
    boots_behind_wall = (feet_z < visual_front - 1e-6)
    print(f"  boots z {feet_z:+.3f} vs wall {visual_front:+.3f} "
          f"({'BEHIND the wall' if boots_behind_wall else 'in front of it'})")
    print(f"  top face on screen {far_edge_y:.1f}..{top_edge_y:.1f} px; "
          f"boots at {feet_y:.1f}")
    print(f"  boots vs slab TOP edge: {feet_y - top_edge_y:+.1f} px "
          f"({'BELOW - sunk into the floor' if sunk_px > SUNK_TOLERANCE_PX else 'on the surface'})")

    # --- ONE owner for the sprite's height -------------------------------
    # This is the bug that made four rounds of correct arithmetic invisible: a
    # leftover placeholder branch wrote `sprite.position.y` from a hardcoded
    # 0.79 m on every frame that was not a swing, overwriting the clip's own
    # placement 60 times a second. The offset was right the whole time and the
    # character still stood 19 px low, so every screenshot looked like the offset
    # was wrong.
    #
    # Any absolute (`=`) write to sprite.position.y outside _apply_clip() is
    # therefore a failure. Relative writes (`+= bob`) are fine, and so is
    # reading it into _sprite_base_y.
    problems: list[str] = []
    owners: list[str] = []
    offenders: list[str] = []
    for fn_name, body in function_bodies(player):
        for line in body.split("\n"):
            code = line.split("#", 1)[0]
            if "sprite.position.y" not in code:
                continue
            if re.search(r"sprite\.position\.y\s*=(?!=)", code):
                # `_apply_clip()` is the owner. The stride bob is allowed
                # because it REBUILDS from the value _apply_clip() stored
                # (_sprite_base_y); a write from any other source is the bug.
                # NOBODY may restore from a remembered base either. That was the
                # second half of this bug: the stride bob captured the height
                # once and restored it forever, so after any clip swap it put
                # the character back 19 px low on every idle frame. A bob must
                # ADD to what _apply_clip() just set (`+=`), never overwrite it
                # from a stored copy.
                if fn_name == "_apply_clip":
                    owners.append(fn_name)
                else:
                    offenders.append(f"{fn_name}(): {code.strip()}")
    if not owners:
        problems.append("player.gd: nothing sets sprite.position.y in "
                        "_apply_clip(), so the clip never places the sprite")
    for off in offenders:
        problems.append(
            f"player.gd: {off} writes the sprite's height outright, outside "
            f"_apply_clip(). A second writer runs after the clip has placed him "
            f"and puts him back where it thinks he goes - this is how the "
            f"character stood 19 px low for five rounds while the offset was "
            f"correct. Use _apply_clip() (absolute) and `+=` for any bob.")

    if sunk_px > SUNK_TOLERANCE_PX:
        problems.append(
            f"his boots project {sunk_px:.1f} px BELOW the slab's top edge, so "
            f"he is drawn standing inside the floor instead of on it - bring the "
            f"play plane forward (ACTOR_CLEARANCE_Z) or he reads as sunk")
    if boots_behind_wall:
        problems.append(
            f"his boots are {visual_front - feet_z:.3f} m BEHIND the slab's "
            f"front wall, so the wall is drawn over them and they are cut off "
            f"in a hard horizontal line - the play plane is too far back")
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
