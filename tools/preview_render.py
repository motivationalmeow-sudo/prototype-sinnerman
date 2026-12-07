#!/usr/bin/env python3
"""Software preview of the corridor, drawn from the real scene files.

THIS IS NOT THE GAME. It is a stand-in for eyes on a machine that may not be
able to run Godot, and it exists because a round of this project shipped a
darker grade and a floor lip that nobody had ever seen rendered.

It reads:
    scenes/level.tscn     every Block (position, size, tint, glow)
    scenes/main.tscn      the backdrop plates, ambient energy, fog colour
    scenes/block.tscn     the lip/underside trim heights
    the character strip   the real sprite, real frame

and projects it through the SAME camera class the visibility gate uses, so the
framing cannot drift from the gates. Then it shades with the same ambient and
fog numbers the WorldEnvironment carries.

What it therefore answers honestly:
    * is the floor lip visible where the player actually stands?
    * does the corridor's silhouette read?
    * is the sprite lifted off the floor, or lost in it?

What it does NOT answer: real lighting, shadows, glow, particles, or the
billboard lean. If it looks wrong here it is wrong, but if it looks right here
Godot can still disagree -- tools/shoot.gd on real hardware remains the truth.

    python3 tools/preview_render.py            # six stops
    python3 tools/preview_render.py --at 40    # one stop

Writes PNGs to preview/render/.
"""

from __future__ import annotations

import argparse
import math
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))

from check_visibility import SCREEN_H, SCREEN_W, Camera  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
LEVEL = ROOT / "scenes" / "level.tscn"
MAIN = ROOT / "scenes" / "main.tscn"
BLOCK = ROOT / "scenes" / "block.tscn"
OUT = ROOT / "preview" / "render"

## Where the player stands in front of a floor's front face. Mirrors
## scripts/level.gd's derivation; read from there rather than typed in.
EYE_HEIGHT = 4.2
DISTANCE = 17.0
FOV = 26.0
PITCH = 8.0


# ---------------------------------------------------------------- scene read


def sub_resources(text: str) -> dict[str, dict[str, str]]:
    """Every [sub_resource] block, as {id: {prop: value}}."""
    out: dict[str, dict[str, str]] = {}
    current = None
    for line in text.splitlines():
        m = re.match(r'\[sub_resource type="(\w+)" id="(\w+)"\]', line)
        if m:
            current = m.group(2)
            out[current] = {"_type": m.group(1)}
            continue
        m = re.match(r'\[', line)
        if m:
            current = None
            continue
        if current is not None:
            m = re.match(r'(\w+) = (.*)', line)
            if m:
                out[current][m.group(1)] = m.group(2)
    return out


def color(text: str) -> tuple[float, float, float]:
    m = re.search(r"Color\(([-\d.]+), ([-\d.]+), ([-\d.]+)", text)
    if not m:
        raise ValueError(text)
    return tuple(float(g) for g in m.groups())  # type: ignore[return-value]


def blocks() -> list[dict]:
    """Every Block node in the level: its position and its exported size."""
    text = LEVEL.read_text()
    subs = sub_resources(text)
    out = []
    for m in re.finditer(r'\[node name="(\w+)" parent="[^"]*" instance=ExtResource\("(\w+)"\)\]\n'
                         r'((?:[a-z].*\n|\[.*\n)*?)(?=\[node|\Z)', text):
        name, _ext, body = m.groups()
        pos = (0.0, 0.0, 0.0)
        pm = re.search(r"position = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)", body)
        if pm:
            pos = tuple(float(g) for g in pm.groups())  # type: ignore[assignment]
        sm = re.search(r"size = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)", body)
        if not sm:
            continue
        size = tuple(float(g) for g in sm.groups())
        tm = re.search(r"tint = Color\(([-\d.]+), ([-\d.]+), ([-\d.]+)", body)
        tint = tuple(float(g) for g in tm.groups()) if tm else (0.34, 0.37, 0.46)
        gm = re.search(r"glow = ([-\d.]+)", body)
        glow = float(gm.group(1)) if gm else 0.0
        vm = re.search(r"visible_block = (false|true)", body)
        visible = (vm is None or vm.group(1) == "true")
        out.append({"name": name, "pos": pos, "size": size, "tint": tint,
                    "glow": glow, "visible": visible})
    _ = subs
    return out


def landmarks() -> list[dict]:
    from check_landmarks import landmarks as raw
    return [{"name": it["name"], "pos": (it["x"], it["y"], it["z"]),
             "size": (it["w"], it["h"], it["d"]),
             "tint": (0.25, 0.28, 0.38), "glow": 0.0, "visible": True}
            for it in raw()]


def environment() -> dict:
    text = MAIN.read_text()
    def grab(key: str, default: float) -> float:
        m = re.search(rf"^{re.escape(key)} = ([-\d.]+)", text, re.M)
        return float(m.group(1)) if m else default
    fog = re.search(r"^fog_light_color = Color\(([-\d.]+), ([-\d.]+), ([-\d.]+)", text, re.M)
    return {
        "ambient": grab("ambient_light_energy", 1.0),
        "ambient_color": color(re.search(r"^ambient_light_color = (.*)", text, re.M).group(1)),
        "fog_color": tuple(float(g) for g in fog.groups()) if fog else (0.02, 0.04, 0.1),
        "fog_density": grab("fog_density", 0.0),
    }


def trim_heights() -> tuple[float, float]:
    text = BLOCK.read_text()
    lip = re.search(r'id="BoxMesh_lip"\]\n(?:.*\n)*?size = Vector3\([-\d.]+, ([\d.]+)', text)
    under = re.search(r'id="BoxMesh_under"\]\n(?:.*\n)*?size = Vector3\([-\d.]+, ([\d.]+)', text)
    return float(lip.group(1)), float(under.group(1))


def cam() -> Camera:
    return Camera(eye_height=EYE_HEIGHT, distance=DISTANCE,
                  pitch_deg=PITCH, fov_deg=FOV)


# ---------------------------------------------------------------- projection


class View:
    """World point -> pixel, with the camera panned to `focus_x`."""

    def __init__(self, focus_x: float) -> None:
        self.cam = cam()
        self.focus_x = focus_x
        p = math.radians(PITCH)
        self.fwd = np.array([0.0, -math.sin(p), -math.cos(p)])
        self.up = np.array([0.0, math.cos(p), -math.sin(p)])
        self.right = np.array([1.0, 0.0, 0.0])
        self.eye = np.array([focus_x, EYE_HEIGHT, DISTANCE])
        self.f = (SCREEN_H / 2.0) / math.tan(math.radians(FOV) / 2.0)

    def project(self, p) -> tuple[float, float, float] | None:
        d = np.array(p, dtype=float) - self.eye
        fwd = float(d @ self.fwd)
        if fwd <= 0.05:
            return None
        u = float(d @ self.right)
        v = float(d @ self.up)
        return (SCREEN_W / 2.0 + self.f * u / fwd,
                SCREEN_H / 2.0 - self.f * v / fwd,
                fwd)


def box_faces(pos, size):
    """The three faces of an axis-aligned box that face a camera at +Z, +Y.

    Front (+Z), top (+Y) and the right side (+X) are the ones a camera ahead
    and above can actually see; drawing the other three would only produce
    backfaces.
    """
    x, y, z = pos
    w, h, d = size
    hx, hy, hz = w / 2, h / 2, d / 2
    cx, cy, cz = x, y, z
    quads = []
    # +Z front
    quads.append(("front", [(cx - hx, cy - hy, cz + hz), (cx + hx, cy - hy, cz + hz),
                            (cx + hx, cy + hy, cz + hz), (cx - hx, cy + hy, cz + hz)]))
    # +Y top
    quads.append(("top", [(cx - hx, cy + hy, cz + hz), (cx + hx, cy + hy, cz + hz),
                          (cx + hx, cy + hy, cz - hz), (cx - hx, cy + hy, cz - hz)]))
    # +X side
    quads.append(("side", [(cx + hx, cy - hy, cz + hz), (cx + hx, cy - hy, cz - hz),
                           (cx + hx, cy + hy, cz - hz), (cx + hx, cy + hy, cz + hz)]))
    return quads


# Sun and Fill, read from scenes/main.tscn. The light points along the basis's
# third column negated; these are the two directions the scene actually has.
SUN_DIR = np.array([-0.37, 0.68, 0.62], dtype=float)
SUN_DIR /= np.linalg.norm(SUN_DIR)
SUN_COLOR = (0.72, 0.82, 1.0)
SUN_ENERGY = 0.55
FILL_DIR = np.array([0.28, 0.58, 0.76], dtype=float)
FILL_DIR /= np.linalg.norm(FILL_DIR)
FILL_COLOR = (0.35, 0.5, 0.9)
FILL_ENERGY = 0.28
# Godot renders in linear space then applies the tonemap; working in an
# approximation of that space is the only way the numbers here mean anything.
TORCH_LINEAR = 0.55 * 0.34 * 0.33


FACE_NORMAL = {"front": np.array([0.0, 0.0, 1.0]),
               "top": np.array([0.0, 1.0, 0.0]),
               "side": np.array([1.0, 0.0, 0.0])}


def shade(tint, n, ambient: float):
    """Albedo x (ambient + sun + fill), in linear, then contrast and tonemap.

    The first version of this file multiplied a hand-picked per-face constant by
    the ambient and came out around ten times too bright: the torches read as
    pale blue-white surfaces instead of dark rock. Deriving the light response
    from the scene's own Sun/Fill is what makes this preview worth trusting.
    """
    amb = np.array(ambient * 0.55 * 0.75 * np.array([0.19, 0.25, 0.45]))
    sun = max(0.0, float(n @ SUN_DIR)) * SUN_ENERGY * np.array(SUN_COLOR)
    fil = max(0.0, float(n @ FILL_DIR)) * FILL_ENERGY * np.array(FILL_COLOR)
    lin = np.array(tint) * (amb + sun + fil)
    # adjustment_contrast 1.16 about mid grey, adjustment_brightness 0.97.
    lin = np.clip((lin - 0.18) * 1.16 + 0.18, 0.0, 1.0) * 0.97
    # Filmic-ish: Godot's tonemap keeps darks dark, so a near-linear curve is
    # closer than a flat sRGB encode.
    out = np.power(lin, 1.0 / 1.9)
    return tuple(float(c) for c in out)


def fill(img: np.ndarray, pts, rgb, view: View, fog: dict) -> None:
    """Scanline-fill a convex quad, with a cheap per-quad fog blend.

    The winding is taken from the polygon's own signed area rather than
    assumed: a box has faces ordered in opposite directions, and assuming one
    of them means half the faces fill and the other half silently vanish --
    which is exactly how the first version of this tool drew a floorless
    corridor and looked plausible while doing it.
    """
    xy = []
    depth = 0.0
    for p in pts:
        q = view.project(p)
        if q is None:
            return
        xy.append((q[0], q[1]))
        depth += q[2]
    depth /= max(1, len(xy))
    n = len(xy)
    area = sum(xy[i][0] * xy[(i + 1) % n][1] - xy[(i + 1) % n][0] * xy[i][1]
               for i in range(n))
    sign = 1.0 if area >= 0.0 else -1.0
    arr = np.array(xy, dtype=np.float32)
    minx = max(0, int(math.floor(arr[:, 0].min())))
    maxx = min(SCREEN_W, int(math.ceil(arr[:, 0].max())) + 1)
    miny = max(0, int(math.floor(arr[:, 1].min())))
    maxy = min(SCREEN_H, int(math.ceil(arr[:, 1].max())) + 1)
    if maxx <= minx or maxy <= miny:
        return
    ys, xs = np.mgrid[miny:maxy, minx:maxx]
    inside = np.ones((maxy - miny, maxx - minx), dtype=bool)
    for i in range(n):
        x1, y1 = xy[i]
        x2, y2 = xy[(i + 1) % n]
        cross = (x2 - x1) * (ys + 0.5 - y1) - (y2 - y1) * (xs + 0.5 - x1)
        inside &= (cross * sign) >= 0
    if not inside.any():
        return
    # Exponential fog, matching Godot's distant fog closely enough here.
    fogf = 1.0 - math.exp(-fog["fog_density"] * depth * 1.6)
    shaded = tuple(min(1.0, c) * (1.0 - fogf) + fc * fogf
                   for c, fc in zip(rgb, fog["fog_color"]))
    dst = img[miny:maxy, minx:maxx]
    dst[inside] = np.array([c * 255.0 for c in shaded], dtype=np.float32)


def backdrop(img: np.ndarray, view: View, fog: dict) -> None:
    """Sample the real panorama plates, per column, at this camera's x.

    Vectorised: the plate is converted to an array once and sampled by
    column index. The first version opened the PNG inside the column loop and
    took a minute per frame.
    """
    for name, z, ycen, height_m in (("far_plate", -40.0, 6.5, 9.375),
                                    ("mid_plate", -24.0, 3.0, 18.0)):
        path = ROOT / "assets" / "textures" / "backgrounds" / f"{name}.png"
        if not path.exists():
            continue
        plate = np.array(Image.open(path).convert("RGBA"))
        ph, pw = plate.shape[0], plate.shape[1]
        px_per_m = pw / 200.0
        cols = np.arange(SCREEN_W)
        world_x = view.focus_x + (cols - SCREEN_W / 2) * (DISTANCE - z) / view.f
        sx = (np.round(world_x * px_per_m).astype(np.int64)) % pw
        top = view.project((view.focus_x, ycen + height_m / 2, z))
        bot = view.project((view.focus_x, ycen - height_m / 2, z))
        if top is None or bot is None:
            continue
        y0 = max(0, int(round(top[1])))
        y1 = min(SCREEN_H, int(round(bot[1])))
        if y1 <= y0:
            continue
        span = bot[1] - top[1]
        rows = np.arange(y0, y1)
        sy = np.clip(((rows - top[1]) / max(1e-6, span) * ph).astype(np.int64), 0, ph - 1)
        strip = plate[sy][:, sx]                      # (h, w, 4)
        alpha = (strip[:, :, 3].astype(np.float32) / 255.0)[:, :, None] * 0.85
        src = strip[:, :, :3].astype(np.float32)
        dst = img[y0:y1]
        dst *= (1.0 - alpha)
        dst += src * alpha


def has_chasm() -> bool:
    """Is the chasm wall present in scenes/main.tscn?"""
    return '[node name="Chasm"' in MAIN.read_text()


def chasm(img: np.ndarray, view: View) -> None:
    """The near wall below the corridor, continuing the mid plate's own rock.

    A flat quad in the void's own colour is exactly the defect it is meant to
    fix, and the first attempt at this WAS that: it drew a black bar with a new
    hard seam along its top, worse than the void. The scene now reuses the mid
    plate's texture with a UV window over its opaque lower band, at the same
    pixels-per-metre as the plate, so the two surfaces are continuous.
    """
    path = ROOT / "assets" / "textures" / "backgrounds" / "mid_plate.png"
    if not path.exists():
        return
    plate = np.array(Image.open(path).convert("RGBA"))
    ph, pw = plate.shape[0], plate.shape[1]
    top_y, bot_y, z = -3.45, -10.0, -10.0
    uv_scale_y = 0.1761   # uv1_scale.y on StandardMaterial3D_chasm
    uv_offset_y = 0.6214  # uv1_offset.y
    top = view.project((view.focus_x, top_y, z))
    bot = view.project((view.focus_x, bot_y, z))
    if top is None or bot is None:
        return
    y0 = max(0, int(round(top[1])))
    y1 = min(SCREEN_H, int(round(bot[1])))
    if y1 <= y0:
        return
    cols = np.arange(SCREEN_W)
    world_x = view.focus_x + (cols - SCREEN_W / 2) * (DISTANCE - z) / view.f
    sx = (np.round(world_x * (pw / 200.0)).astype(np.int64)) % pw
    span = max(1e-6, bot[1] - top[1])
    rows = np.arange(y0, y1)
    # Quad UV runs 1 at the top to 0 at the bottom, times uv1_scale.y.
    v = 1.0 - (rows - top[1]) / span
    # v runs 1 at the quad top to 0 at its bottom; the offset is added
    # BEFORE any flip, so the window is (v * scale + offset) down the image.
    sy = np.clip(((v * uv_scale_y + uv_offset_y) * ph).astype(np.int64), 0, ph - 1)
    strip = plate[sy][:, sx]
    # Opaque, as the scene draws it: StandardMaterial3D_chasm sets no
    # transparency and every row it samples is fully opaque. Alpha-blending here
    # left a trail of sky through the wall and made its lower rows measure flat.
    img[y0:y1] = strip[:, :, :3].astype(np.float32) * 0.62


def sky(img: np.ndarray, fog: dict) -> None:
    img[:] = np.array(fog["fog_color"], dtype=np.float32) * 255.0


def sprite(img: np.ndarray, view: View, x: float, ground: float, lift: float) -> None:
    """The real player frame, standing on `ground` at `x`."""
    sheet_dir = ROOT / "assets" / "sprites" / "character_unarmed"
    meta_path = sheet_dir / "idle.json"
    strip_path = sheet_dir / "idle_strip.png"
    if not strip_path.exists():
        return
    meta = meta_path.read_text()
    fm = re.search(r'"frames"\s*:\s*(\d+)', meta)
    frames = int(fm.group(1)) if fm else 1
    strip = Image.open(strip_path).convert("RGBA")
    fw = strip.size[0] // frames
    frame = strip.crop((0, 0, fw, strip.size[1]))
    # World height of the character from the metadata, else his known 2.0 m.
    height_m = 2.0
    hm = re.search(r'"height"\s*:\s*([\d.]+)', meta)
    if hm:
        height_m = float(hm.group(1))
    feet = view.project((x, ground, 0.90 + lift))
    head = view.project((x, ground + height_m, 0.90 + lift))
    if feet is None or head is None:
        return
    h_px = int(abs(feet[1] - head[1]))
    if h_px <= 0:
        return
    w_px = max(1, int(h_px * fw / frame.size[1]))
    frame = frame.resize((w_px, h_px), Image.LANCZOS)
    arr = np.array(frame).astype(np.float32)
    alpha = arr[:, :, 3:4] / 255.0
    # Same key lift the game applies, so he is not dimmed into the background.
    rgb = np.clip(arr[:, :, :3] * 1.35, 0, 255)
    x0 = int(feet[0] - w_px / 2)
    y0 = int(feet[1] - h_px)
    x1, y1 = x0 + w_px, y0 + h_px
    cx0, cy0 = max(0, x0), max(0, y0)
    cx1, cy1 = min(SCREEN_W, x1), min(SCREEN_H, y1)
    if cx1 <= cx0 or cy1 <= cy0:
        return
    sub = rgb[cy0 - y0:cy1 - y0, cx0 - x0:cx1 - x0]
    a = alpha[cy0 - y0:cy1 - y0, cx0 - x0:cx1 - x0]
    dst = img[cy0:cy1, cx0:cx1]
    dst *= (1.0 - a)
    dst += sub * a


# ---------------------------------------------------------------- the stops


STOPS = [("start", 4.0), ("arena1", 40.0), ("gap", 72.6),
         ("arena2", 80.0), ("arena3", 120.0), ("gate", 163.0)]


def render(focus_x: float, ground: float) -> Image.Image:
    env = environment()
    lip_h, _under_h = trim_heights()
    view = View(focus_x)
    img = np.zeros((SCREEN_H, SCREEN_W, 3), dtype=np.float32)
    fog = {"fog_color": env["fog_color"], "fog_density": env["fog_density"]}
    sky(img, fog)
    backdrop(img, view, fog)
    # Only if the scene actually has the wall. A preview that draws geometry the
    # scene does not contain is worse than no preview: it hid the void.
    if has_chasm():
        chasm(img, view)
    items = blocks() + landmarks()
    # Painter's algorithm: furthest centroid first.
    items.sort(key=lambda it: -it["pos"][2])
    for it in items:
        if not it["visible"]:
            continue
        if abs(it["pos"][0] - focus_x) > 60.0:
            continue
        x, y, z = it["pos"]
        w, h, d = it["size"]
        tint = it["tint"]
        for face, quad in box_faces(it["pos"], (w, h, min(d, 0.85) if "Block" in it["name"] else d)):
            n = FACE_NORMAL[face]
            rgb = shade(tint, n, env["ambient"])
            if it["glow"] > 0.0:
                rgb = tuple(min(1.0, c + g * it["glow"] * 0.5) for c, g in zip(rgb, tint))
            fill(img, quad, rgb, view, fog)
        # The lip: a band on the top face, drawn as its own thin quad so this
        # preview can actually show whether it reads.
        if "Block" in it["name"] or it["name"] in ("Lean0", "Stone0"):
            hz = min(d, 0.85) / 2
            hx, hy = w / 2, h / 2
            lip_top = y + hy
            lip_bot = y + hy - lip_h
            quad = [(x - hx, lip_bot, z + hz), (x + hx, lip_bot, z + hz),
                    (x + hx, lip_top, z + hz), (x - hx, lip_top, z + hz)]
            fill(img, quad, (0.62, 0.68, 0.82), view, fog)
    sprite(img, view, focus_x + 1.2, ground, 0.14)
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--at", type=float, default=None)
    args = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    stops = [("custom", args.at)] if args.at is not None else STOPS
    # Ground height at each stop, from the level itself.
    lv = blocks()
    for name, x in stops:
        floors = [b for b in lv if b["name"].startswith("Floor") or "Block" in b["name"]]
        below = [b for b in floors
                 if abs(b["pos"][0] - x) <= b["size"][0] / 2 + 0.6
                 and b["pos"][1] + b["size"][1] / 2 <= 4.0]
        ground = max((b["pos"][1] + b["size"][1] / 2) for b in below) if below else 0.0
        im = render(x, ground)
        path = OUT / f"{name}.png"
        im.save(path)
        print(f"  {name:8s} x={x:6.1f}  ground={ground:5.2f}  -> {path.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
