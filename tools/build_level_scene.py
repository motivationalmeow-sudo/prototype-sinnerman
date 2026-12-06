#!/usr/bin/env python3
"""Write scenes/level.tscn as real nodes: 38 floors, 6 shards, 26 souls, 3 hearts.

Before this, level.tscn was an empty Node3D and every ledge was a Vector3 in a
const array in scripts/level.gd, instantiated at runtime. That made the level
thing you could only edit in a text editor: nothing in the editor showed where a
jump was, and moving a ledge meant editing a number.

Now the scene IS the level. This tool converts the authored data once, and after
that scenes/level.tscn is hand-editable in the editor and this tool is only for
regenerating from scratch.

    python3 tools/build_level_scene.py

It is deliberately one-way and refuses to overwrite without --force, so it can
never quietly destroy scene edits made in the editor.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LEVEL_GD = ROOT / "scripts" / "level.gd"
OUT = ROOT / "scenes" / "level.tscn"

PLAY_Z = 0.45
SLAB_DEPTH = 1.2
SLAB_SIZE_Z = 0.85
SHARD_Z = -1.2
HALO_RANGE = 2.8
HALO_LIFT = 0.8


def from_scene(text: str) -> dict:
    """Read the authored layout back out of an existing scenes/level.tscn.

    The scene is the source of truth, so regenerating starts from the scene -
    not from level.gd, which no longer holds a layout at all.
    """
    spans: list[tuple[float, float, float]] = []
    for m in re.finditer(
            r'\[node name="Floor\d+" parent="Floors" instance=ExtResource\("2"\)\]\n'
            r'position = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)\n'
            r'size = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)',
            text):
        cx, cy, _cz, sx, sy, _sz = (float(v) for v in m.groups())
        spans.append((cx - sx * 0.5, cx + sx * 0.5, cy + sy * 0.5))
    if not spans:
        raise SystemExit("build_level_scene: no Floor blocks found in the scene")

    def positions(group: str) -> list[tuple[float, float, float]]:
        out = []
        for m in re.finditer(
                r'\[node name="[^"]+" (?:type="Marker3D" )?parent="'
                + group +
                r'"\]\nposition = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)',
                text):
            out.append(tuple(float(v) for v in m.groups()))
        return out

    shards = []
    for m in re.finditer(r'\[node name="Shard\d+" type="MeshInstance3D" parent="Decor"\]\n'
                         r'position = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)\n'
                         r'mesh = SubResource\("BoxMesh_shard\d+"\)', text):
        x, y, _z = (float(v) for v in m.groups())
        height_m = re.search(rf'id="BoxMesh_shard{len(shards)}"\]\nsize = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)', text)
        height = float(height_m.group(2)) if height_m else 1.0
        shards.append((x, y, height))

    return {"solids": spans, "shards": shards,
            "souls": positions("SoulSpots"), "hearts": positions("HeartSpots"),
            "checkpoints": [p[0] for p in positions("Checkpoints")]}


def const_array(text: str, name: str) -> str:
    m = re.search(rf"const {name}: Array = \[(.*?)\n\]", text, re.S)
    if not m:
        raise SystemExit(f"build_level_scene: cannot find {name} in level.gd")
    return m.group(1)


def solids(text: str) -> list[tuple[float, float, float]]:
    out = []
    for line in const_array(text, "SOLIDS").splitlines():
        nums = re.findall(r"-?\d+\.?\d*", line.split("#")[0])
        if len(nums) >= 3:
            out.append((float(nums[0]), float(nums[1]), float(nums[2])))
    return out


def pairs(text: str, name: str) -> list[tuple[float, float]]:
    return [(float(a), float(b)) for a, b in
            re.findall(r"\[([-\d.]+),\s*([-\d.]+)\]", const_array(text, name))]


def triples(text: str, name: str) -> list[tuple[float, float, float]]:
    return [(float(a), float(b), float(c)) for a, b, c in
            re.findall(r"\[([-\d.]+),\s*([-\d.]+),\s*([-\d.]+)\]",
                       const_array(text, name))]


def checkpoints(text: str) -> list[float]:
    """CHECKPOINTS are Vector2(x, y) entries; only X is used at runtime."""
    return [float(a) for a, _b in
            re.findall(r"Vector2\(([-\d.]+),\s*([-\d.]+)\)",
                       const_array(text, "CHECKPOINTS"))]


def ground_height(spans: list[tuple[float, float, float]], x: float) -> float:
    best = -1.0
    for x0, x1, top in spans:
        if x0 <= x <= x1:
            best = max(best, top)
    return max(best, 0.0)


def num(v: float) -> str:
    """Godot writes floats without trailing zeros; keep the file tidy."""
    if v == int(v):
        return str(int(v))
    return f"{v:.6g}"


def tran(x: float, y: float, z: float) -> str:
    return (f"Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, "
            f"{num(x)}, {num(y)}, {num(z)})")


def colour(r: float, g: float, b: float) -> str:
    return f"Color({num(r)}, {num(g)}, {num(b)}, 1)"


def build(data: dict) -> str:
    spans = data["solids"]
    # Shards and spots are absolute positions in the scene, so the height above
    # ground is derived here for the writer below.
    shards = data["shards"]
    souls = [(x, y - ground_height(spans, x)) for x, y, _z in data["souls"]]
    hearts = [(x, y - ground_height(spans, x)) for x, y, _z in data["hearts"]]
    marks = data["checkpoints"]

    parts: list[str] = []
    ext_resources = 2
    sub_resources = len(shards) + 1
    parts.append(f'[gd_scene load_steps={ext_resources + sub_resources + 1} '
                 f'format=3]\n')
    parts.append('[ext_resource type="Script" path="res://scripts/level.gd" id="1"]')
    parts.append('[ext_resource type="PackedScene" path="res://scenes/block.tscn" id="2"]')
    parts.append('')
    parts.append('[node name="Level" type="Node3D"]')
    parts.append('script = ExtResource("1")')
    parts.append('')

    # --- floors ---------------------------------------------------------
    parts.append('[node name="Floors" type="Node3D" parent="."]')
    parts.append('')
    for i, (x0, x1, top) in enumerate(spans):
        width = x1 - x0
        cx = (x0 + x1) * 0.5
        cy = top - SLAB_DEPTH * 0.5
        # Same tint ramp the runtime builder used: cooler toward the portal.
        t = min(max(cx / (14.0 * 12), 0.0), 1.0)
        r = 0.34 + (0.17 - 0.34) * t
        g = 0.37 + (0.21 - 0.37) * t
        b = 0.46 + (0.30 - 0.46) * t
        parts.append(f'[node name="Floor{i:02d}" parent="Floors" '
                     f'instance=ExtResource("2")]')
        parts.append(f'position = Vector3({num(cx)}, {num(cy)}, {num(PLAY_Z)})')
        parts.append(f'size = Vector3({num(width)}, {num(SLAB_DEPTH)}, {num(SLAB_DEPTH)})')
        parts.append(f'visual_size_z = {num(SLAB_SIZE_Z)}')
        parts.append(f'visual_offset_z = {num(PLAY_Z - SLAB_SIZE_Z * 0.5)}')
        parts.append(f'tint = {colour(r, g, b)}')
        parts.append('')

    # The two end rails. Invisible: they stop the level being fallen off the
    # ends, and nothing else.
    #
    # The far rail used to sit at x=58.2, which was the end of the corridor when
    # it was five screens long. The level grew to fourteen screens and the rail
    # did not move with it, so an invisible 8 m wall stood in the running lane
    # at the START of the third screen and nothing in the game ever removed it.
    # The player could not get past it, and no gate noticed: it is a legal node
    # with a legal size in a legal place.
    #
    # Derived from the floors now, so growing the level can never strand a wall
    # in the middle of it again.
    last_x1 = max(end for _x0, end, _top in spans)
    for i, cx in enumerate((-2.2, last_x1 + 2.2)):
        parts.append(f'[node name="Rail{i}" parent="Floors" instance=ExtResource("2")]')
        parts.append(f'position = Vector3({num(cx)}, 1.5, {num(PLAY_Z)})')
        parts.append('visible_block = false')
        parts.append(f'size = Vector3(0.6, {num(8.0)}, {num(SLAB_DEPTH)})')
        parts.append('')

    # --- decoration -----------------------------------------------------
    parts.append('[node name="Decor" type="Node3D" parent="."]')
    parts.append('')
    for i, (x, y, height) in enumerate(shards):
        # Each shard has its own height, so each needs its own BoxMesh. Sharing
        # one sub-resource would draw all six at the first shard's size.
        parts.append(f'[node name="Shard{i}" type="MeshInstance3D" parent="Decor"]')
        parts.append(f'position = Vector3({num(x)}, {num(y)}, {num(SHARD_Z)})')
        parts.append(f'mesh = SubResource("BoxMesh_shard{i}")')
        parts.append('material_override = SubResource("StandardMaterial3D_shard")')
        parts.append('')

    # --- soul spots -----------------------------------------------------
    parts.append('[node name="SoulSpots" type="Node3D" parent="."]')
    parts.append('')
    for i, (x, lift) in enumerate(souls):
        y = ground_height(spans, x) + lift
        parts.append(f'[node name="Soul{i:02d}" type="Marker3D" parent="SoulSpots"]')
        parts.append(f'position = Vector3({num(x)}, {num(y)}, {num(PLAY_Z)})')
        parts.append('')

    # --- heart spots ----------------------------------------------------
    parts.append('[node name="HeartSpots" type="Node3D" parent="."]')
    parts.append('')
    for i, (x, lift) in enumerate(hearts):
        y = ground_height(spans, x) + lift
        parts.append(f'[node name="Heart{i}" type="Marker3D" parent="HeartSpots"]')
        parts.append(f'position = Vector3({num(x)}, {num(y)}, {num(PLAY_Z)})')
        parts.append('')

    # --- checkpoints ----------------------------------------------------
    parts.append('[node name="Checkpoints" type="Node3D" parent="."]')
    parts.append('')
    for i, x in enumerate(marks):
        y = ground_height(spans, x) + 0.15
        parts.append(f'[node name="Checkpoint{i}" type="Marker3D" parent="Checkpoints"]')
        parts.append(f'position = Vector3({num(x)}, {num(y)}, {num(PLAY_Z)})')
        parts.append('')

    body = "\n".join(parts).rstrip("\n") + "\n"

    # Sub-resources go at the top, after the ext_resources.
    sub = ""
    for i, (_x, _y, height) in enumerate(shards):
        sub += (f'\n[sub_resource type="BoxMesh" id="BoxMesh_shard{i}"]\n'
                f'size = Vector3(0.28, {num(height)}, 0.8)\n')
    sub += ('\n[sub_resource type="StandardMaterial3D" id="StandardMaterial3D_shard"]\n'
            'albedo_color = Color(0.16, 0.18, 0.24, 1)\n'
            'metallic = 0.08\n'
            'roughness = 0.9\n')
    body = body.replace(
        '[node name="Level" type="Node3D"]',
        sub.lstrip("\n") + '\n[node name="Level" type="Node3D"]', 1)
    return body


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--force", action="store_true",
                    help="overwrite an existing scenes/level.tscn")
    args = ap.parse_args()

    if OUT.exists() and not args.force:
        print(f"build_level_scene: {OUT.relative_to(ROOT)} already exists.\n"
              f"  The scene is the source of truth now - edit it in the editor.\n"
              f"  Pass --force to regenerate it from scripts/level.gd.")
        return 0

    if not OUT.exists():
        print(f"build_level_scene: {OUT.relative_to(ROOT)} does not exist; "
              f"nothing to read the layout from")
        return 1
    text = build(from_scene(OUT.read_text()))
    OUT.write_text(text)
    floors = text.count('parent="Floors"')
    souls = text.count('parent="SoulSpots"')
    hearts = text.count('parent="HeartSpots"')
    marks = text.count('parent="Checkpoints"')
    shards = text.count('parent="Decor"')
    print(f"wrote {OUT.relative_to(ROOT)}: {floors} floors, {shards} shards, "
          f"{souls} soul spots, {hearts} heart spots, {marks} checkpoints")
    return 0


if __name__ == "__main__":
    sys.exit(main())
