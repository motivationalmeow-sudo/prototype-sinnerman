#!/usr/bin/env python3
"""Read the authored level layout out of scenes/level.tscn.

Shared by check_level, check_lighting and preview_level. The level used to be
const arrays in scripts/level.gd; it is now real nodes, so anything that reasons
about the corridor has to read the scene - otherwise a gate keeps passing
against a layout nobody plays.

Kept in one place on purpose: three copies of this parser would drift, and a
gate that parses the wrong file is worse than no gate.
"""

from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LEVEL_SCENE = ROOT / "scenes" / "level.tscn"
PLAY_Z = 0.45
HALO_LIFT = 0.8


def _text() -> str:
    return LEVEL_SCENE.read_text()


def solids() -> list[tuple[float, float, float]]:
    """Every Floor block as (x_start, x_end, top_y), sorted by x.

    Read from the block's `size` export, which block.gd keeps in step with the
    real CollisionShape3D - the shape the player stands on.
    """
    out = []
    for m in re.finditer(
            r'\[node name="Floor\d+" parent="Floors" instance=ExtResource\("2"\)\]\n'
            r'position = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)\n'
            r'size = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)',
            _text()):
        cx, cy, _cz, sx, sy, _sz = (float(v) for v in m.groups())
        out.append((cx - sx * 0.5, cx + sx * 0.5, cy + sy * 0.5))
    out.sort()
    return out


def floor_blocks() -> list[dict]:
    """Every Floor block with the geometry the editor would show."""
    out = []
    for m in re.finditer(
            r'\[node name="Floor\d+" parent="Floors" instance=ExtResource\("2"\)\]\n'
            r'position = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)\n'
            r'size = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)\n'
            r'(?:visual_size_z = ([-\d.]+)\n)?'
            r'(?:visual_offset_z = ([-\d.]+)\n)?',
            _text()):
        cx, cy, cz, sx, sy, sz = (float(v) for v in m.groups()[:6])
        out.append({
            "centre": (cx, cy, cz),
            "size": (sx, sy, sz),
            "visual_size_z": float(m.group(7)) if m.group(7) else 0.85,
            "visual_offset_z": float(m.group(8)) if m.group(8) else 0.45,
        })
    return out


def _positions(group: str) -> list[tuple[float, float, float]]:
    return [tuple(float(v) for v in m.groups()) for m in re.finditer(
        r'\[node name="[^"]+" type="Marker3D" parent="' + group + r'"\]\n'
        r'position = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)', _text())]


def shards() -> list[tuple[float, float, float]]:
    """Decor shards as (x, y, height)."""
    out = []
    text = _text()
    for i, m in enumerate(re.finditer(
            r'\[node name="Shard\d+" type="MeshInstance3D" parent="Decor"\]\n'
            r'position = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)', text)):
        x, y, _z = (float(v) for v in m.groups())
        height_m = re.search(
            rf'id="BoxMesh_shard{i}"\]\nsize = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)',
            text)
        out.append((x, y, float(height_m.group(2)) if height_m else 1.0))
    return out


def soul_spots() -> list[tuple[float, float]]:
    """Soul markers as (x, y)."""
    return [(x, y) for x, y, _z in _positions("SoulSpots")]


def heart_spots() -> list[tuple[float, float]]:
    return [(x, y) for x, y, _z in _positions("HeartSpots")]


def checkpoints() -> list[float]:
    return [x for x, _y, _z in _positions("Checkpoints")]


def rails() -> list[tuple[float, float]]:
    """Every invisible end rail as (centre_x, half_width).

    A rail is a Block with `visible_block = false`: an 8 m tall wall on the
    solid layer with nothing drawn. It is legal and it is invisible, which is
    exactly why one sat in the middle of the corridor for months.
    """
    out = []
    for m in re.finditer(
            r'\[node name="Rail\d+" parent="Floors" instance=ExtResource\("2"\)\]\n'
            r'position = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)\n'
            r'visible_block = false\n'
            r'size = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)',
            _text()):
        cx = float(m.group(1))
        sx = float(m.group(4))
        out.append((cx, sx * 0.5))
    return out


def ground_height_at(x: float, spans: list[tuple[float, float, float]]) -> float:
    best = -1.0
    for x0, x1, top in spans:
        if x0 <= x <= x1:
            best = max(best, top)
    return max(best, 0.0)


def arenas() -> list[tuple[float, str]]:
    """Arena trigger markers as (x, name), left to right."""
    out = []
    for m in re.finditer(
            r'\[node name="Arena\d+_(\w+)" type="Marker3D" parent="Arenas"\]\n'
            r'position = Vector3\(([-\d.]+),', _text()):
        out.append((float(m.group(2)), m.group(1)))
    out.sort()
    return out


def shrines() -> list[tuple[float, float]]:
    """Shrine instances as (x, y) - they are authored in level.tscn."""
    out = []
    for m in re.finditer(
            r'\[node name="Shrine\d+" parent="Shrines" '
            r'instance=ExtResource\("[^"]+"\)\]\nposition = Vector3\(([-\d.]+), ([-\d.]+),',
            _text()):
        out.append((float(m.group(1)), float(m.group(2))))
    out.sort()
    return out
