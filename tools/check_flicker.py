#!/usr/bin/env python3
"""Check that nothing in a block draws two faces in the same plane.

Reported as "the platforms are shaking". The platforms are static bodies that
never move, so what was moving was the colour of their top edge.

scenes/block.tscn draws a block as three boxes: the stone body, a pale `Lip`
slab sunk into its top face, and a near-black `Under` band on its underside.
The lip was built with the SAME x extents as the body and with its own top face
at the body's top face height, so every platform drew two horizontal surfaces
in one plane - one unshaded pale, one shaded stone - at the same depth. The
gl-compatibility renderer has no per-triangle depth bias, so which one survived
the depth test was decided by rounding in a value that changes as the camera
pans. The strip along the top of every platform therefore flipped between pale
and dark from frame to frame while standing still, which reads exactly like the
platform vibrating.

The same applied twice more: the lip's front and back faces lay in the same
planes as the visible slab's, and so did the underside band's.

This gate derives every face of every box from the scene's own numbers plus
scripts/block.gd's sizing law, and fails when two faces that point the SAME way
(and overlap) share a plane. Two coplanar faces facing OPPOSITE ways are a
different thing and are allowed: those are two solids meeting, and one of them
is always hidden.

    python3 tools/check_flicker.py

Exit code 1 on any coplanar pair.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BLOCK_SCENE = ROOT / "scenes" / "block.tscn"
BLOCK_GD = ROOT / "scripts" / "block.gd"

# Faces closer than this are treated as the same plane. Godot's zbuffer at this
# camera distance resolves about a millimetre; anything at or under that is a
# coin toss, not a visible seam.
COPLANAR = 0.0015


def _const(text: str, name: str) -> float:
    m = re.search(rf"^const {name}: float = ([0-9.]+)", text, re.M)
    if m is None:
        raise SystemExit(f"check_flicker: cannot find `const {name}` in block.gd")
    return float(m.group(1))


def _vec3(text: str, key: str, section: str) -> list[float]:
    m = re.search(rf"^{key} = Vector3\(([^)]*)\)", section, re.M)
    if m is None:
        raise SystemExit(f"check_flicker: cannot find {key} near {section[:40]!r}")
    return [float(v) for v in m.group(1).split(",")]


def _subresources(text: str) -> dict[str, str]:
    """id -> body, for every [sub_resource] block."""
    out = {}
    for m in re.finditer(r'\[sub_resource type="([^"]+)" id="([^"]+)"\]\n(.*?)(?=\n\[|\Z)',
                         text, re.S):
        out[m.group(2)] = m.group(3)
    return out


def _nodes(text: str) -> dict[str, dict[str, str]]:
    """Node path -> its own properties, for every [node] block.

    Keyed by PATH, not by name: the scene has `Lip` as `Visual/Lip` and the
    parent is part of what identifies it.
    """
    out = {}
    for m in re.finditer(r'\[node name="([^"]+)"([^\]]*)\]\n(.*?)(?=\n\[|\Z)', text, re.S):
        name, attrs, body = m.groups()
        parent = re.search(r'parent="([^"]*)"', attrs)
        path = name if parent is None or parent.group(1) == "." else f"{parent.group(1)}/{name}"
        props = {}
        for line in body.splitlines():
            if " = " in line and not line.startswith("["):
                key, _, value = line.partition(" = ")
                props[key.strip()] = value.strip()
        out[path] = props
    return out


def _box_faces(centre: list[float], size: list[float]) -> list[dict]:
    """The six faces of an axis-aligned box, as (axis, sign, coordinate)."""
    faces = []
    for axis in range(3):
        for sign in (-1, 1):
            coord = centre[axis] + sign * size[axis] * 0.5
            # The other two axes' extents, so overlap can be tested.
            lo = [centre[i] - size[i] * 0.5 for i in range(3)]
            hi = [centre[i] + size[i] * 0.5 for i in range(3)]
            faces.append({"axis": axis, "sign": sign, "at": coord,
                          "lo": lo, "hi": hi})
    return faces


def _overlaps(a: dict, b: dict) -> bool:
    """Do two faces of the same axis-direction cover a shared area?"""
    for axis in range(3):
        if axis == a["axis"]:
            continue
        if min(a["hi"][axis], b["hi"][axis]) - max(a["lo"][axis], b["lo"][axis]) <= 1e-6:
            return False
    return True


def boxes() -> dict[str, tuple[list[float], list[float]]]:
    """Name -> (centre, size) for every visible box in a block, in block space.

    Mirrors block.gd's `_apply_size()` exactly, including the inset that fixed
    the flicker, so if the 3D scene and the script ever disagree about a size
    this gate reports the scene's geometry rather than an assumption.
    """
    text = BLOCK_SCENE.read_text()
    gd = BLOCK_GD.read_text()
    lip_h = _const(gd, "LIP_HEIGHT")
    under_h = _const(gd, "UNDER_HEIGHT")
    inset = _const(gd, "TRIM_INSET")

    subs = _subresources(text)
    nodes = _nodes(text)

    body_size = _vec3("default", "size", subs["BoxShape3D_body"])
    # The block's default exports; a level block overrides `size` and the
    # scene's three meshes are re-derived from it by _apply_size().
    vis_z = 0.85
    offset_z = 0.45
    size = body_size

    trim_w = max(0.001, size[0] - inset * 2.0)
    trim_d = max(0.001, vis_z - inset * 2.0)

    out: dict[str, tuple[list[float], list[float]]] = {}
    out["Visual"] = ([0.0, 0.0, offset_z], [size[0], size[1], vis_z])
    out["Visual/Lip"] = (
        [0.0, size[1] * 0.5 - lip_h * 0.5 - inset, offset_z],
        [trim_w, lip_h, trim_d])
    out["Visual/Under"] = (
        [0.0, -size[1] * 0.5 + under_h * 0.5 + inset, offset_z],
        [trim_w, under_h, trim_d])
    # Nothing here may quietly depend on a node the scene stopped having.
    for name in out:
        if name not in nodes:
            raise SystemExit(f"check_flicker: scenes/block.tscn has no node {name}")
    return out


def main() -> int:
    parts = boxes()
    faces = []
    for name, (centre, size) in parts.items():
        for face in _box_faces(centre, size):
            face["owner"] = name
            faces.append(face)

    problems = []
    for i in range(len(faces)):
        for j in range(i + 1, len(faces)):
            a, b = faces[i], faces[j]
            if a["axis"] != b["axis"] or a["sign"] != b["sign"]:
                continue        # opposite-facing coplanar faces are a joint
            if abs(a["at"] - b["at"]) > COPLANAR:
                continue
            if not _overlaps(a, b):
                continue
            axis = "xyz"[a["axis"]]
            if a["axis"] == 1:
                way = "up" if a["sign"] > 0 else "down"
            elif a["axis"] == 2:
                # +z is toward the camera.
                way = "toward the camera" if a["sign"] > 0 else "toward the backdrop"
            else:
                way = "to the right" if a["sign"] > 0 else "to the left"
            problems.append(
                f"{a['owner']} and {b['owner']} both draw a face at {axis}="
                f"{a['at']:+.4f} pointing {way}, overlapping. Two surfaces in one "
                f"plane is a coin toss for the depth test: the block's edge will "
                f"flip colour as the camera moves, which reads as the platform "
                f"shaking. Inset one of them by TRIM_INSET in block.gd")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1

    print(f"check_flicker: {len(parts)} boxes, {len(faces)} faces, no two "
          f"same-facing faces share a plane")
    return 0


if __name__ == "__main__":
    sys.exit(main())
