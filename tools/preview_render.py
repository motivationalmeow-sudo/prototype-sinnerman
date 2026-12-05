#!/usr/bin/env python3
"""Offline preview renderer for SINNERMAN: RUN (2.5D build).

There is no Godot binary in the authoring sandbox, so this script reads the
real scene data (main.tscn camera + arena, the billboard PNGs) and renders a
software preview of the same framing with numpy/Pillow. It is a *composition*
check, not a renderer: it deliberately mimics the visible pieces only
(ground, sea, billboards standing on their pivots, glows, HUD band).

    pip install --break-system-packages Pillow numpy
    python3 tools/preview_render.py            # writes preview/frame.png
    python3 tools/preview_render.py --seed 3   # a different ring layout

The output is committed as a design reference in preview/.
"""

from __future__ import annotations

import argparse
import math
import random
import json
import re
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SPRITES = ROOT / "assets" / "sprites"
TEXTURES = ROOT / "assets" / "textures"
OUT = ROOT / "preview"

W, H = 1152, 648


# ---------------------------------------------------------------- scene data
def read_transform(block: str) -> tuple[np.ndarray, np.ndarray]:
    m = re.search(r"transform = Transform3D\(([^)]*)\)", block)
    if not m:
        return np.eye(3), np.zeros(3)
    n = [float(x) for x in m.group(1).split(",")]
    # Godot writes Transform3D as basis ROWS followed by the origin
    # (core/variant/variant_parser.cpp, case Variant::TRANSFORM3D), so the
    # matrix is used directly and the local axes are its COLUMNS:
    # axis_i = basis[:, i]. Do not transpose.
    basis = np.array([n[0:3], n[3:6], n[6:9]], dtype=float)
    return basis, np.array(n[9:12])


def load_main_scene():
    text = (ROOT / "scenes" / "main.tscn").read_text()
    blocks = re.split(r"^\[node ", text, flags=re.M)
    cam = None
    fov = 50.0
    rig = (np.eye(3), np.zeros(3))
    for b in blocks:
        head = b.split("]\n")[0]
        if head.startswith('name="CameraRig"'):
            rig = read_transform(b)
        if head.startswith('name="Camera3D"'):
            cam = read_transform(b)
            fm = re.search(r"fov = ([\d.]+)", b)
            if fm:
                fov = float(fm.group(1))
    return cam, rig, fov


def load_shapes():
    """Arena size + ground plane size straight from the scene."""
    text = (ROOT / "scenes" / "main.tscn").read_text()
    gm = re.search(r'PlaneMesh_ground"\]\nsize = Vector2\(([\d.]+), ([\d.]+)\)', text)
    ground = (float(gm.group(1)), float(gm.group(2))) if gm else (25.2, 16.8)
    return ground


# ---------------------------------------------------------------- projection
class Camera:
    def __init__(self, cam, rig, fov, w=W, h=H):
        # `basis` maps local axes to world columns (see read_transform).
        basis, origin = cam
        self.basis = basis
        self.eye = origin + rig[1]
        self.fwd = -basis[:, 2]   # Godot cameras look down local -Z
        self.right = basis[:, 0]
        self.up = basis[:, 1]
        # Sanity: a diorama camera must look down at the shelf. If this ever
        # fails the scene camera is pitched the wrong way and the engine shows
        # nothing but sky (that is exactly what shipped once).
        if self.fwd[1] >= -0.2:
            raise SystemExit(
                f"preview: camera is not looking down at the shelf "
                f"(forward={np.round(self.fwd, 3)}). Check main.tscn/Camera3D.")
        self.t = math.tan(math.radians(fov) / 2.0)
        self.aspect = w / h
        self.w, self.h = w, h

    def to_cam(self, p):
        v = np.asarray(p, dtype=float) - self.eye
        return np.array([v @ self.right, v @ self.up, v @ self.fwd])

    def project(self, p):
        x, y, z = self.to_cam(p)
        if z <= 0.05:
            return None
        return (self.w / 2 + (x / z) / (self.t * self.aspect) * (self.w / 2),
                self.h / 2 - (y / z) / self.t * (self.h / 2), z)


def ground_point(cam: Camera, sx: float, sy: float) -> np.ndarray:
    """Pixel -> point on y=0 plane (ray cast)."""
    ndc_x = (sx - cam.w / 2) / (cam.w / 2)
    ndc_y = -(sy - cam.h / 2) / (cam.h / 2)
    d = cam.fwd + cam.right * (ndc_x * cam.t * cam.aspect) + cam.up * (ndc_y * cam.t)
    d = d / np.linalg.norm(d)
    if abs(d[1]) < 1e-6:
        return np.array([0, 0, 0], dtype=float)
    s = -cam.eye[1] / d[1]
    return cam.eye + d * s


# ---------------------------------------------------------------- drawing
def draw_ground(cam: Camera, ground_size, rng) -> Image.Image:
    ground = Image.open(TEXTURES / "ground.png").convert("RGB")
    sea = Image.open(TEXTURES / "sea.png").convert("RGB")

    # Sample the sea over the whole frame via the y=0 plane (the sea is a big
    # plane 0.16 m below, close enough for a preview).
    step = 8
    img = Image.new("RGB", (W // step, H // step))
    px = img.load()
    sea_c = np.asarray(sea, dtype=np.float32)
    for gy in range(H // step):
        for gx in range(W // step):
            p = ground_point(cam, gx * step + step / 2, gy * step + step / 2)
            u = (p[0] / 9.0 * 512) % 512
            v = (p[2] / 9.0 * 512) % 512
            px[gx, gy] = tuple(int(c) for c in sea_c[int(v), int(u)])
    img = img.resize((W, H), Image.BILINEAR).filter(ImageFilter.GaussianBlur(1.2))

    # Ground plane: inverse-map each ground pixel.
    gimg = Image.new("RGB", (W // 3, H // 3), (6, 8, 14))
    gpx = gimg.load()
    g_c = np.asarray(ground, dtype=np.float32)
    half_x, half_z = ground_size[0] / 2, ground_size[1] / 2
    for gy in range(H // 3):
        sy = gy * 3
        for gx in range(W // 3):
            sx = gx * 3
            p = ground_point(cam, sx, sy)
            if abs(p[0]) <= half_x and abs(p[2]) <= half_z:
                u = (p[0] / ground_size[0] * 512 * 1.0) % 512
                v = (p[2] / ground_size[1] * 512 * 1.0) % 512
                gpx[gx, gy] = tuple(int(c) for c in g_c[int(v), int(u)])
    gimg = gimg.resize((W, H), Image.BILINEAR)
    img = Image.composite(gimg, img, Image.new("L", (W, H), 255).point(lambda v: v))

    # Only use the ground inside the plane mask.
    mask = Image.new("L", (W // 3, H // 3), 0)
    mpx = mask.load()
    for gy in range(H // 3):
        for gx in range(W // 3):
            p = ground_point(cam, gx * 3, gy * 3)
            if abs(p[0]) <= half_x and abs(p[2]) <= half_z:
                mpx[gx, gy] = 255
    mask = mask.resize((W, H), Image.BILINEAR).filter(ImageFilter.GaussianBlur(2))
    base = Image.composite(gimg, img, mask)

    return base


def draw_walls(base: Image.Image, cam: Camera, half_x: float, half_z: float) -> Image.Image:
    """Raised stone walls around the shelf, painted far-to-near in 4 quads."""
    cliff = Image.open(TEXTURES / "cliff.png").convert("RGB")
    cap = Image.open(TEXTURES / "cliff_cap.png").convert("RGBA")
    wall_h = 2.6
    # Each wall: 4 bottom/top corners in world space, drawn as a textured quad.
    walls = [
        ("north", [(-half_x, 0, -half_z), (half_x, 0, -half_z)],
         [(-half_x, wall_h, -half_z), (half_x, wall_h, -half_z)]),
        ("east", [(half_x, 0, -half_z), (half_x, 0, half_z)],
         [(half_x, wall_h, -half_z), (half_x, wall_h, half_z)]),
        ("south", [(-half_x, 0, half_z), (half_x, 0, half_z)],
         [(-half_x, wall_h, half_z), (half_x, wall_h, half_z)]),
        ("west", [(-half_x, 0, half_z), (-half_x, 0, -half_z)],
         [(-half_x, wall_h, half_z), (-half_x, wall_h, -half_z)]),
    ]
    for name, bl, tl in walls:
        p0 = cam.project(bl[0]); p1 = cam.project(bl[1])
        t0 = cam.project(tl[0]); t1 = cam.project(tl[1])
        if None in (p0, p1, t0, t1):
            continue
        xs = [p0[0], p1[0], t0[0], t1[0]]
        ys = [p0[1], p1[1], t0[1], t1[1]]
        x0, x1 = int(max(0, min(xs))), int(min(W, max(xs)) + 1)
        y0, y1 = int(max(0, min(ys))), int(min(H, max(ys)) + 1)
        if x1 - x0 < 2 or y1 - y0 < 2:
            continue
        qw, qh = x1 - x0, y1 - y0
        quad = Image.new("RGB", (qw, qh))
        qpx = quad.load()
        # approximate: stretch the cliff tile across the quad's width
        for yy in range(qh):
            v = int((yy / qh) * cliff.height * 1.2) % cliff.height
            for xx in range(qw):
                u = int((xx / qw) * cliff.width * max(1.0, qw / 220.0)) % cliff.width
                qpx[xx, yy] = cliff.getpixel((u, v))
        # light: north wall faces the camera and catches the moon, the others
        # fall away into shadow.
        shade = {"north": 0.95, "east": 0.55, "south": 0.72, "west": 0.62}[name]
        arr = np.asarray(quad, dtype=np.float32) * shade
        quad = Image.fromarray(arr.astype(np.uint8))

        mask = Image.new("L", (qw, qh), 0)
        ImageDraw.Draw(mask).rectangle([0, 0, qw - 1, qh - 1], fill=255)
        base.paste(quad, (x0, y0), mask)
        # Moonlit cap along the top of the wall.
        strip = Image.new("RGBA", (qw, max(3, qh // 5)), (0, 0, 0, 0))
        for yy in range(strip.height):
            a = int(120 * (1 - yy / strip.height))
            ImageDraw.Draw(strip).line([(0, yy), (qw, yy)], fill=(150, 170, 205, a))
        base.alpha_composite(strip, (x0, y0))
    return base


CHARACTER = ROOT / "assets" / "sprites" / "character"


def character_cell(anim: str):
    """Cell height (px) of an imported animation strip, or None."""
    meta = CHARACTER / f"{anim}.json"
    if not meta.exists():
        return None
    data = json.loads(meta.read_text())
    return int(data.get("cell_height", 0)) or None


def drawn_cell_height(anim: str) -> float:
    """Drawn height in metres of one animation's cell, matching player.gd.

    pixel_size = character_height / reference_ink_cell_px, and Sprite3D draws
    the whole cell, so:
        drawn_height = cell_px * pixel_size
    which is why a canvas-anchored cell (574 px) is drawn far taller than the
    character's own 1.9 m of ink.
    """
    meta = CHARACTER / f"{anim}.json"
    if not meta.exists():
        return 1.9
    cell = int(json.loads(meta.read_text())["cell_height"])
    return cell * (1.9 / 188.0)


def standing_character_height() -> float:
    """Drawn height (m) of the character's upright ink, matching player.gd.

    player.gd sizes the billboard from the STANDING ink of the upright batches
    (idle/run/attack) at `character_height` metres. A cell is taller than that
    because it also holds the swing, so the drawn sprite is taller than the
    character - convert back so the preview matches.
    """
    body = 1.9
    upright = ["idle", "run", "attack"]
    inks = []
    for anim in upright:
        meta = CHARACTER / f"{anim}.json"
        if meta.exists():
            d = json.loads(meta.read_text())
            inks.append(float(d.get("ink_height_px", 0)) * float(d.get("scale", 1.0)))
    ref = max(inks) if inks else 0.0
    if ref <= 0.0:
        return body
    # Reference cell = the tallest tight (ink-anchored) cell: those are the
    # cells drawn at "character size". Canvas-anchored cells (run/jump/roll) are
    # 574 px and would report a wildly wrong height.
    cells = []
    for anim in upright:
        meta = CHARACTER / f"{anim}.json"
        if meta.exists():
            d = json.loads(meta.read_text())
            if d.get("anchor", "ink") == "ink":
                cells.append(int(d.get("cell_height", 0)))
    cell = max(cells) if cells else 212
    # pixel_size = body / ref  =>  a cell of `cell` px is `cell * body / ref` m
    return cell * body / ref


def character_figure(anim: str, preferred_frame: int = 0):
    """One frame of a strip, cropped to the character's ink.

    Returns (path, figure_height_m, lift_m) where `lift_m` is how far the ink
    sits above the shelf in that frame — a canvas-anchored run/jump frame is
    drawn mid-air, and the preview must show that rather than hanging a huge
    empty cell (and its glow) off the ground.
    """
    meta = CHARACTER / f"{anim}.json"
    if not meta.exists():
        return None, 0.0, 0.0
    data = json.loads(meta.read_text())
    strip = CHARACTER / str(data.get("strip", ""))
    if not strip.exists():
        return None, 0.0, 0.0
    cw, ch = int(data["cell_width"]), int(data["cell_height"])
    frames = int(data.get("frames", 1))
    idx = max(0, min(frames - 1, preferred_frame))
    cell = Image.open(strip).convert("RGBA").crop((idx * cw, 0, (idx + 1) * cw, ch))
    box = cell.getbbox()
    if box is None:
        return None, 0.0, 0.0
    px = 1.9 / 188.0                                  # matches player.gd
    ground_row = float(data.get("ground_row_px", ch))
    figure_h = (box[3] - box[1]) * px
    lift = max(0.0, (ground_row - box[3])) * px       # ink above the ground row
    out = Path(tempfile.gettempdir()) / f"preview_{anim}_{idx}_ink.png"
    cell.crop(box).save(out)
    return out, figure_h, lift


def character_frame(anim: str, preferred_frame: int = 0):
    """Extract one cell of an imported strip as a temp PNG; returns its path."""
    meta = CHARACTER / f"{anim}.json"
    if not meta.exists():
        return None
    data = json.loads(meta.read_text())
    strip = CHARACTER / str(data.get("strip", ""))
    if not strip.exists():
        return None
    cw, ch = int(data["cell_width"]), int(data["cell_height"])
    frames = int(data.get("frames", 1))
    idx = max(0, min(frames - 1, preferred_frame))
    img = Image.open(strip).convert("RGBA").crop((idx * cw, 0, (idx + 1) * cw, ch))
    out = Path(tempfile.gettempdir()) / f"preview_{anim}_{idx}.png"
    img.save(out)
    return out


def billboard_paste(base: Image.Image, cam: Camera, path: Path, pos, size_m,
                    flip=False, modulate=(1.0, 1.0, 1.0, 1.0), glow_color=None,
                    glow_scale=1.0, cell_height: int | None = None) -> None:
    """Paste a sprite as a camera-facing billboard standing on `pos`."""
    sprite = Image.open(path).convert("RGBA")
    if cell_height:
        # Strip cell: the sprite is N cells wide, so the *cell* is the quad.
        sprite = sprite.crop((0, 0, int(sprite.width * cell_height / sprite.height),
                              cell_height))
    aspect = sprite.width / sprite.height
    world_h = size_m
    # pixel_size = size_m / sprite height (metres per pixel)
    ps = world_h / sprite.height
    anchor = np.asarray(pos, dtype=float)
    # Project the pivot (bottom centre) and the top centre.
    bottom = cam.project(anchor)
    top = cam.project(anchor + np.array([0, world_h, 0]))
    if bottom is None or top is None:
        return
    screen_h = abs(bottom[1] - top[1])
    if screen_h < 1:
        return
    screen_w = screen_h * aspect
    if flip:
        sprite = sprite.transpose(Image.FLIP_LEFT_RIGHT)
    if modulate != (1, 1, 1, 1):
        r, g, b, a = modulate
        arr = np.asarray(sprite, dtype=np.float32)
        arr[..., 0] *= r
        arr[..., 1] *= g
        arr[..., 2] *= b
        arr[..., 3] *= a
        sprite = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    sprite = sprite.resize((max(1, int(screen_w)), max(1, int(screen_h))), Image.LANCZOS)

    x = int(bottom[0] - sprite.width / 2)
    y = int(bottom[1] - sprite.height)
    base.alpha_composite(sprite, (max(0, x), max(0, y))) if False else None

    # depth sort handled by caller via a layer list; here just composite
    if glow_color is not None:
        halo = Image.new("RGBA", (sprite.width * 2, sprite.height * 2), (0, 0, 0, 0))
        hd = ImageDraw.Draw(halo)
        cx, cy = halo.width // 2, halo.height // 2
        r = int(max(sprite.width, sprite.height) * 0.5 * glow_scale)
        for i in range(6, 0, -1):
            a = int(18 * glow_color[3] * (i / 6.0) ** 2)
            hd.ellipse([cx - r * i / 6, cy - r * i / 6, cx + r * i / 6, cy + r * i / 6],
                       fill=(glow_color[0], glow_color[1], glow_color[2], a))
        halo = halo.filter(ImageFilter.GaussianBlur(6))
        base.paste(halo, (x - sprite.width // 2, y + sprite.height - halo.height // 2), halo)

    base.paste(sprite, (x, y), sprite)


def shadow_blob(base: Image.Image, cam: Camera, pos, radius_m: float, strength=90) -> None:
    p = cam.project(np.asarray(pos, dtype=float))
    if p is None:
        return
    # Ellipse flattened by the camera pitch.
    edge = cam.project(np.asarray(pos, dtype=float) + np.array([radius_m, 0, 0]))
    if edge is None:
        return
    rx = abs(edge[0] - p[0])
    ry = max(2.0, rx * 0.42)
    layer = Image.new("RGBA", (int(rx * 2) + 4, int(ry * 2) + 4), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.ellipse([2, 2, layer.width - 2, layer.height - 2], fill=(0, 0, 0, strength))
    layer = layer.filter(ImageFilter.GaussianBlur(3))
    base.paste(layer, (int(p[0] - layer.width / 2), int(p[1] - layer.height / 2)), layer)


def hud_overlay(base: Image.Image, souls=2, total=5, hp=3, t="00:41") -> None:
    d = ImageDraw.Draw(base, "RGBA")
    d.rectangle([0, 0, W, 74], fill=(5, 7, 18, 158))
    d.rectangle([0, 74, W, 76], fill=(90, 158, 242, 92))
    font = None
    for candidate in ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
                      "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"):
        if Path(candidate).exists():
            font = ImageFont.truetype(candidate, 26)
            small = ImageFont.truetype(candidate, 20)
            big = ImageFont.truetype(candidate, 30)
            break
    if font is None:
        return
    d.text((16, 6), "HP  " + "♥" * hp + "♡" * (3 - hp), font=font, fill=(255, 115, 128))
    d.text((16, 42), f"Souls:  {souls} / {total}", font=small, fill=(115, 230, 255))
    d.text((W // 2 - 42, 16), t, font=big, fill=(235, 240, 255))
    tiny = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 15)
    # Bottom row mirrors hud.gd's help line: controls left, best run right.
    keys = "WASD move   LMB/Space dash   RMB/E leap   Q brace   F smite   R restart"
    d.text((16, 620), keys, font=tiny, fill=(158, 173, 199))
    best = "Best: 3 souls · fastest 01:08 · 2 wins"
    bw = d.textlength(best, font=tiny)
    d.text((W - 16 - bw, 621), best, font=tiny, fill=(184, 189, 209))
    # Four verb meters, mirroring hud.gd's 2x2 grid: dash / leap / brace / smite.
    meters = (("DASH  LMB / Space", 736, 20, (60, 210, 255, 230), 1.0),
              ("LEAP  RMB / E", 942, 20, (130, 255, 180, 230), 0.62),
              ("BRACE  Q", 736, 46, (255, 216, 115, 230), 1.0),
              ("SMITE  F", 942, 46, (255, 140, 128, 230), 1.0))
    for caption, x, y, tint, frac in meters:
        d.text((x, y - 13), caption, font=tiny, fill=(180, 200, 225))
        d.rounded_rectangle([x, y, x + 194, y + 8], 4, fill=(255, 255, 255, 26))
        d.rounded_rectangle([x, y, x + int(194 * frac), y + 8], 4, fill=tint)


def vignette(base: Image.Image) -> Image.Image:
    v = Image.open(TEXTURES / "vignette.png").convert("RGBA").resize((W, H), Image.BILINEAR)
    base = base.convert("RGBA")
    base.alpha_composite(v)
    return base


# ---------------------------------------------------------------- scene layout
def layout(seed: int):
    rng = random.Random(seed)
    rocks = []
    placed = [(0.0, 3.7), (0.0, -4.2)]
    tries = 0
    while len(rocks) < 6 and tries < 600:
        tries += 1
        x, z = rng.uniform(-5.5, 5.5), rng.uniform(-3.4, 3.4)
        if any(math.hypot(x - px, z - pz) < 2.4 for px, pz in placed):
            continue
        if any(math.hypot(x - rx, z - rz) < 1.9 for rx, rz, _, _ in rocks):
            continue
        rocks.append((x, z, rng.uniform(0.7, 1.25), rng.uniform(0.9, 1.7)))
    souls = []
    while len(souls) < 5:
        x, z = rng.uniform(-5.5, 5.5), rng.uniform(-3.4, 3.4)
        if any(math.hypot(x - rx, z - rz) < 1.4 for rx, rz, _, _ in rocks):
            continue
        if any(math.hypot(x - sx, z - sz) < 1.4 for sx, sz in souls):
            continue
        souls.append((x, z))
    return rocks, souls


def render(seed: int = 1, out: Path | None = None) -> Path:
    cam_data, rig, fov = load_main_scene()
    cam = Camera(cam_data, rig, fov)
    ground_size = load_shapes()
    rocks, souls = layout(seed)

    base = draw_ground(cam, ground_size, random.Random(seed)).convert("RGBA")
    base = draw_walls(base, cam, ground_size[0] / 2, ground_size[1] / 2)

    # Darken toward night (the 3D scene relies on lights; emulate that).
    arr = np.asarray(base, dtype=np.float32)[..., :3] * 0.85
    base = Image.fromarray(arr.astype(np.uint8)).convert("RGBA")

    # Assemble drawable billboards with depth for painter's-algorithm sorting.
    items = []

    def add(depth_pos, fn):
        items.append((cam.to_cam(depth_pos)[2], fn))

    for (x, z, radius, height) in rocks:
        tint = random.Random(f"{seed}{x}{z}").uniform(0.75, 1.05)
        add((x, 0, z), lambda x=x, z=z, radius=radius, height=height, tint=tint: (
            shadow_blob(base, cam, (x, 0, z), radius * 0.9),
            billboard_paste(base, cam, SPRITES / "rock_1.png", (x, 0, z), height * 1.25,
                            modulate=(tint, tint, tint * 1.05, 1.0))))

    for (x, z) in souls:
        add((x, 0, z), lambda x=x, z=z: (
            billboard_paste(base, cam, SPRITES / "soul.png", (x, -.25, z), 0.95,
                            glow_color=(90, 235, 255, 1.0), glow_scale=1.6)))

    # Hounds: near-side and far-side so the composition is readable.
    hounds = [(-3.1, -0.6, True), (2.6, 1.9, False), (4.4, -3.1, True)]
    for (x, z, flip) in hounds:
        add((x, 0, z), lambda x=x, z=z, flip=flip: (
            shadow_blob(base, cam, (x, 0, z), 0.55),
            billboard_paste(base, cam, SPRITES / "hound.png", (x, 0, z), 0.98,
                            flip=flip, glow_color=(255, 70, 40, 0.8), glow_scale=0.9)))

    # Portal up against the north edge; player in the south.
    add((0, 0, -4.2), lambda: (
        shadow_blob(base, cam, (0, 0, -4.2), 0.9, 70),
        billboard_paste(base, cam, SPRITES / "portal_open.png", (0, 0, -4.2), 2.35,
                        glow_color=(90, 235, 255, 1.0), glow_scale=1.5)))
    # Player: the character's own ink, at the size and height the game draws it.
    PLAYER_Z = 2.4  # must match PLAYER_SPAWN in scripts/main.gd
    player_tex, player_h, player_lift = character_figure("run", preferred_frame=3)
    player_cell = None
    if player_tex is None:
        player_tex, player_h, player_lift = SPRITES / "player.png", 1.35, 0.0
    add((0, 0, PLAYER_Z), lambda: (
        shadow_blob(base, cam, (0, 0, PLAYER_Z), 0.45 * (1.0 + player_lift)),
        billboard_paste(base, cam, player_tex, (0, player_lift, PLAYER_Z), player_h,
                        cell_height=player_cell,
                        glow_color=(255, 140, 100, 0.7), glow_scale=1.1)))

    # Far objects first.
    for _, fn in sorted(items, key=lambda kv: -kv[0]):
        fn()

    base = vignette(base)
    hud_overlay(base)
    base = base.convert("RGB")
    out = out or (OUT / "frame.png")
    out.parent.mkdir(parents=True, exist_ok=True)
    base.save(out)
    print(f"wrote {out.relative_to(ROOT)}  ({out.stat().st_size // 1024} KB)")
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--out", type=str, default="")
    args = ap.parse_args()
    render(args.seed, Path(args.out) if args.out else None)
    return 0


if __name__ == "__main__":
    sys.exit(main())
