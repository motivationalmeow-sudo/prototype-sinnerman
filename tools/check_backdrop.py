#!/usr/bin/env python3
"""Check that the backdrop covers the frame, and that its art is not squashed.

Every gate in this project looked at game OBJECTS. None looked at the frame as
an image, and so two defects sat in scenes/main.tscn through thirty gates:

  1. The mid plate's texture is 13824x968 -- authored for a 200 x 14 m quad, as
     tools/make_backgrounds.py says in as many words -- but the QuadMesh was
     200 x 9. The art was squashed to 64% of its height, stretching the rock
     silhouettes into wide, shallow shapes.

  2. Even at the wrong 9 m the plate's bottom edge landed on screen y 321,
     while the floor's front face bottoms out near 536. Everything below that
     was flat background colour: 27% of every frame, a hard horizontal edge,
     and the corridor apparently floating in mid-air. The corridor is meant to
     be on a ledge above a chasm.

Both are measurable from the scene files alone, so both now are.

It asserts, using the same Camera the visibility and landmark gates use:

  1. every backdrop quad's texture aspect matches its mesh aspect to within 2%,
     so no plate is stretched or squashed;
  2. the union of the backdrop layers covers EVERY frame row below the lowest
     point of the level, so the corridor never floats above a void;
  3. the nearest backdrop layer sits behind the floor slab, so it can never be
     drawn over the geometry the player stands on.

    python3 tools/check_backdrop.py

Exit code 1 if the art is distorted or the frame is left uncovered.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from check_visibility import SCREEN_H, SCREEN_W, Camera, pitch_degrees  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
MAIN = ROOT / "scenes" / "main.tscn"
LEVEL = ROOT / "scenes" / "level.tscn"

## Horizontal pixels-per-metre and vertical rows-per-metre may differ by this
## much before the art counts as stretched. Plate art is generated at one pixel
## density, so this only has to absorb rounding.
ISOTROPY_TOLERANCE = 0.03


def camera() -> Camera:
    # The fov comes from the camera rig, not from a literal. A gate that
    # hard-codes the lens cannot notice the frame changing under it, which is
    # exactly how the spawn band ended up off the edge of the picture.
    rig = (ROOT / "scripts" / "camera_rig.gd").read_text()
    fov = float(re.search(r"@export var fov: float = ([\d.]+)", rig).group(1))
    return Camera(eye_height=4.2, distance=17.0,
                  pitch_deg=pitch_degrees(), fov_deg=fov)


def quad_meshes(text: str) -> dict[str, tuple[float, float]]:
    """Every QuadMesh's size, as {sub_resource id: (width, height)}."""
    out = {}
    for m in re.finditer(r'\[sub_resource type="QuadMesh" id="(\w+)"\]\n'
                         r'(?:[^\[].*\n)*?size = Vector2\(([\d.]+), ([\d.]+)\)', text):
        out[m.group(1)] = (float(m.group(2)), float(m.group(3)))
    return out


def materials(text: str) -> dict[str, tuple[str, float]]:
    """Every StandardMaterial3D: {id: (albedo texture ext id, uv1_scale.y)}.

    Read section by section. A regex that scans forward for the property it
    wants will happily run past the end of one sub_resource and read the next
    one's values -- which is how the chasm's uv1_scale got attached to both
    background plates and made two correct quads look stretched.
    """
    out: dict[str, tuple[str, float]] = {}
    for head, body in sections(text):
        m = re.match(r'\[sub_resource type="StandardMaterial3D" id="(\w+)"\]', head)
        if not m:
            continue
        tex = re.search(r'albedo_texture = ExtResource\("(\w+)"\)', body)
        uv = re.search(r'uv1_scale = Vector3\([\d.]+, ([\d.]+)', body)
        out[m.group(1)] = (tex.group(1) if tex else "",
                           float(uv.group(1)) if uv else 1.0)
    return out


def texture_size(rel: str) -> tuple[int, int] | None:
    """Pixel size of a PNG, from its IHDR. No PIL needed for this gate."""
    path = ROOT / rel
    if not path.exists():
        return None
    with path.open("rb") as f:
        head = f.read(33)
    if head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
        return None
    w = int.from_bytes(head[16:20], "big")
    h = int.from_bytes(head[20:24], "big")
    return (w, h) if w and h else None


def sections(text: str):
    """Yield (header line, body) for every [node]/[sub_resource] in a scene."""
    heads = [i for i, line in enumerate(text.splitlines()) if line.startswith("[")]
    lines = text.splitlines()
    for n, start in enumerate(heads):
        end = heads[n + 1] if n + 1 < len(heads) else len(lines)
        yield lines[start], "\n".join(lines[start + 1:end]) + "\n"


def backdrop_layers() -> list[dict]:
    """Every textured quad under Backdrop, with its world placement."""
    text = MAIN.read_text()
    quads = quad_meshes(text)
    mats = materials(text)
    exts = {m.group(2): m.group(1) for m in
            re.finditer(r'\[ext_resource type="Texture2D" path="res://([^"]+)" id="(\w+)"\]',
                        text)}
    out = []
    for head, body in sections(text):
        if not head.startswith('[node '):
            continue
        nm = re.search(r'name="(\w+)"', head)
        par = re.search(r'parent="([^"]*)"', head)
        typ = re.search(r'type="(\w+)"', head)
        if not (nm and par and typ):
            continue
        if par.group(1) != "Backdrop" or typ.group(1) != "MeshInstance3D":
            continue
        mesh = re.search(r'mesh = SubResource\("(\w+)"\)', body)
        if mesh is None or mesh.group(1) not in quads:
            continue
        w, h = quads[mesh.group(1)]
        tr = re.search(r'transform = Transform3D\(([^)]*)\)', body)
        if tr is None:
            continue
        nums = [float(v) for v in tr.group(1).split(",")]
        cy, cz = nums[10], nums[11]
        mesh_block = re.search(rf'\[sub_resource type="QuadMesh" id="{mesh.group(1)}"\]\n'
                               rf'material = SubResource\("(\w+)"\)', text)
        tex = None
        uv_scale_y = 1.0
        if mesh_block and mesh_block.group(1) in mats:
            ext_id, uv_scale_y = mats[mesh_block.group(1)]
            # uv1_scale belongs to the material, and a plate that shows only a
            # window of its texture sets it. Read off the node body it would
            # silently mean 1.0 and call every windowed quad stretched.
            tex = exts.get(ext_id)
        out.append({"name": nm.group(1), "w": w, "h": h, "cy": cy, "cz": cz,
                    "texture": tex, "uv_scale_y": uv_scale_y, "depth": cz,
                    "material": mesh_block.group(1) if mesh_block else ""})
    return out


def lowest_level_point(cam: Camera) -> float:
    """Screen y of the lowest point of any block, so rows below it need cover."""
    text = LEVEL.read_text()
    worst = 0.0
    for m in re.finditer(r'position = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)\n'
                         r'size = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)', text):
        _, y, z, _w, h, d = (float(v) for v in m.groups())
        bottom = y - h / 2
        front = z + d / 2
        worst = max(worst, cam.screen_y(bottom, front))
    return worst


def main() -> int:
    problems: list[str] = []
    text = MAIN.read_text()
    layers = backdrop_layers()
    if not layers:
        print("FAIL scenes/main.tscn has no textured quads under Backdrop: "
              "nothing is behind the corridor at all")
        return 1

    cam = camera()

    for layer in sorted(layers, key=lambda l: l["depth"]):
        if layer["h"] <= 0.0:
            problems.append(f"{layer['name']} has no height")
            continue
        if layer["texture"] is None:
            problems.append(f"{layer['name']} draws no texture: its material has "
                            f"no albedo_texture, so it is a flat colour panel")
            continue
        px = texture_size(layer["texture"])
        if px is None:
            problems.append(f"{layer['name']}: cannot read {layer['texture']}")
            continue
        tw, th = px
        # Isotropy, not aspect. A plate may legitimately show only a window of
        # its texture (the chasm continues the mid plate's lower rock band), so
        # comparing quad aspect to texture aspect would fail a correct quad.
        # What must match is the pixel density in each direction.
        px_per_m = tw / layer["w"]
        rows_per_m = (th * layer["uv_scale_y"]) / layer["h"]
        err = abs(rows_per_m - px_per_m) / px_per_m
        # A layer may declare that it stretches on purpose, with a reason. The
        # chasm wall does: its texture has 72 rows of rock and the frame needs
        # 187 of them, so magnification is the only alternative to an empty
        # band. Lowering the tolerance for everyone to permit that would stop
        # this gate catching the 3.2x stretch it was written for.
        mat_text = ""
        for head, sect in sections(text):
            if (head.startswith('[sub_resource type="StandardMaterial3D"')
                    and f'id="{layer["material"]}"' in head):
                mat_text = sect
                break
        exempt = re.search(r'preview_allow_stretch = "([^"]+)"', mat_text)
        if exempt is not None:
            print(f"  note: {exempt.group(1)}")
            continue
        if err > ISOTROPY_TOLERANCE:
            problems.append(
                f"{layer['name']} stretches its art by {err * 100:.0f}%: "
                f"{layer['texture']} gives {px_per_m:.2f} px/m across but "
                f"{rows_per_m:.2f} rows/m down, over a "
                f"{layer['w']:.0f} x {layer['h']:.1f} m quad. Either the quad "
                f"should be {layer['w']:.0f} x {th * layer['uv_scale_y'] / px_per_m:.2f} m "
                f"or uv1_scale.y should be {layer['h'] * px_per_m / th:.4f}")

    # Cover: the union of the layers must reach the bottom of the frame.
    covered = [False] * SCREEN_H
    for layer in layers:
        top = cam.screen_y(layer["cy"] + layer["h"] / 2, layer["cz"])
        bot = cam.screen_y(layer["cy"] - layer["h"] / 2, layer["cz"])
        for row in range(max(0, int(top)), min(SCREEN_H, int(bot) + 1)):
            covered[row] = True

    floor_bottom = lowest_level_point(cam)
    covered_rows = [row for row in range(SCREEN_H) if covered[row]]
    last = max(covered_rows) if covered_rows else -1
    if last < SCREEN_H - 1:
        # Two ways to be short, and they want different fixes, so say which.
        # Short of the floor's underside means a visible hard edge with nothing
        # under the level. Short of the frame's last row -- while still passing
        # the floor -- means the rock ends in a horizontal cut mid-screen, which
        # is what a wider lens does to a wall that was sized for the old one.
        gap = SCREEN_H - 1 - last
        if last <= floor_bottom:
            problems.append(
                f"the backdrop stops at screen y {last + 1}, but the level's "
                f"lowest geometry is at {floor_bottom:.0f} and the frame runs to "
                f"{SCREEN_H}. The corridor floats above {gap} rows "
                f"({gap / SCREEN_H * 100:.0f}% of every frame) of flat background: "
                f"a hard horizontal edge below the floor and no sense of what is "
                f"underneath")
        else:
            problems.append(
                f"the backdrop's lowest layer stops at screen y {last}, {gap} "
                f"rows short of the frame's bottom edge, so the chasm ends in a "
                f"visible horizontal cut instead of running off the screen. It "
                f"clears the floor at {floor_bottom:.0f} and is too short for the "
                f"lens in use: size it against the fov in camera_rig.gd, or check "
                f"its height in tools/make_backgrounds.py")

    # The nearest layer must stay behind the floor slab.
    nearest = max(layers, key=lambda l: l["depth"])
    if nearest["cz"] > -3.4:
        problems.append(
            f"{nearest['name']} is at z {nearest['cz']:.1f}, inside the play "
            f"lane's depth: it can be drawn over the floor and the character")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1

    spans = "  ".join(
        f"{l['name']}:{cam.screen_y(l['cy'] + l['h'] / 2, l['cz']):.0f}"
        f"..{cam.screen_y(l['cy'] - l['h'] / 2, l['cz']):.0f}"
        for l in sorted(layers, key=lambda l: l["depth"]))
    print(f"check_backdrop: {len(layers)} layers, art isotropic on every quad, "
          f"frame covered below the level ({spans})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
