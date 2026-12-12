#!/usr/bin/env python3
"""Render the twelve-screen side-scroller level as a contact sheet.

There is no Godot binary in this sandbox, so this reads the real data — the
SOLIDS profile and camera numbers out of scripts/, the background plates and
billboard PNGs out of assets/ — and renders each screen with the same
projection the game camera uses. It is a composition check: does the level
read as a corridor, are the jumps visible, do the four zones differ.

    python3 tools/preview_level.py

Writes preview/level_screens.png (twelve screens in a 3x4 sheet).
"""

from __future__ import annotations

import json
import math
import re
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
TEX = ROOT / "assets" / "placeholders" / "textures"
SPRITES = ROOT / "assets" / "placeholders" / "sprites"
CHARACTER = SPRITES / "character"
OUT = ROOT / "preview" / "level_screens.png"

W, H = 1152, 648
SCREEN_WIDTH = 14.0
SCREEN_COUNT = 12
SCREENS_PER_ZONE = 3
ZONE_COUNT = 4


# ------------------------------------------------------------------- data
def level_numbers() -> dict:
    """SOLIDS, SLAB_DEPTH and the camera framing, straight from the scripts."""
    here = str(Path(__file__).resolve().parent)
    if here not in sys.path:
        sys.path.insert(0, here)
    import level_scene

    # The floors come from the scene, because that is what the game builds.
    solids = level_scene.solids()
    text = (ROOT / "scripts" / "level.gd").read_text()
    depth = float(re.search(r"const SLAB_DEPTH: float = ([\d.]+)", text).group(1))
    # The depth rule that keeps the floor from drawing over the player's legs.
    # These are read, not hardcoded, so a preview can never show geometry the
    # game no longer builds (it did: the preview kept the old deep slab and
    # showed occlusion that had already been fixed).
    # PLAY_Z is a DERIVED constant now - written as a sum across two lines - so
    # it cannot be read with a literal-number regex. Compose it from the parts it
    # is made of, which is what the script does, and fail loudly if a part goes
    # missing rather than rendering at some silent fallback depth.
    parts = {}
    for name in ("FLOOR_Z", "VISUAL_OFFSET_Z", "SLAB_SIZE_Z", "ACTOR_CLEARANCE_Z"):
        m = re.search(rf"const {name}: float = ([\d.]+)", text)
        if m is None:
            raise SystemExit(
                f"preview_level: level.gd no longer declares `const {name}`, which "
                f"PLAY_Z is built from. The preview cannot guess the play plane: "
                f"update this reader alongside the script.")
        parts[name] = float(m.group(1))
    play_z = (parts["FLOOR_Z"] + parts["VISUAL_OFFSET_Z"]
              + parts["SLAB_SIZE_Z"] * 0.5 + parts["ACTOR_CLEARANCE_Z"])
    size_z = parts["SLAB_SIZE_Z"]

    rig = (ROOT / "scripts" / "camera_rig.gd").read_text()
    cam = {
        "eye_height": float(re.search(r"var eye_height: float = ([\d.]+)", rig).group(1)),
        "distance": float(re.search(r"var distance: float = ([\d.]+)", rig).group(1)),
        "pitch": float(re.search(r"var pitch_degrees: float = ([\d.]+)", rig).group(1)),
        "fov": float(re.search(r"var fov: float = ([\d.]+)", rig).group(1)),
    }
    souls = []
    for block in re.findall(r"const SOUL_SPOTS: Array = \[(.*?)\n\]\n", text, re.S):
        body = "\n".join(l.split("#")[0] for l in block.splitlines())
        souls = [(float(a), float(b)) for a, b in
                 re.findall(r"\[\s*(-?\d+\.?\d*)\s*,\s*(-?\d+\.?\d*)\s*\]", body)]
    hearts = []
    for block in re.findall(r"const HEART_SPOTS: Array = \[(.*?)\n\]\n", text, re.S):
        body = "\n".join(l.split("#")[0] for l in block.splitlines())
        hearts = [(float(a), float(b)) for a, b in
                  re.findall(r"\[\s*(-?\d+\.?\d*)\s*,\s*(-?\d+\.?\d*)\s*\]", body)]
    import level_scene
    return {"solids": solids, "slab_depth": depth, "cam": cam,
            "arenas": [x for x, _n in level_scene.arenas()],
            "shrines": [x for x, _y in level_scene.shrines()],
            "landmarks": level_scene.landmark_boxes(),
            "foreground": level_scene.foreground_meshes(),
            "shards": level_scene.shard_meshes(),
            "runes": level_scene.arena_runes(),
            "motes": level_scene.motes(),
            "start_threshold": "@export var show_start_threshold: bool = true" in text,
            "souls": souls, "hearts": hearts,
            "play_z": play_z, "slab_size_z": size_z}


# ----------------------------------------------------------------- camera
class SideCam:
    """Mirrors scripts/camera_rig.gd: -Z forward, tilted down, panning on X."""

    def __init__(self, cam: dict, centre_x: float, w: int = W, h: int = H):
        p = math.radians(-cam["pitch"])
        self.eye = np.array([centre_x, cam["eye_height"], cam["distance"]])
        self.right = np.array([1.0, 0.0, 0.0])
        self.fwd = np.array([0.0, math.sin(p), -math.cos(p)])
        self.up = np.array([0.0, math.cos(p), math.sin(p)])
        self.t = math.tan(math.radians(cam["fov"]) / 2.0)
        self.aspect = w / h
        self.w, self.h = w, h

    def project(self, point):
        v = np.asarray(point, dtype=float) - self.eye
        x = v @ self.right
        y = v @ self.up
        z = v @ self.fwd
        if z <= 0.05:
            return None
        return (self.w / 2 + (x / z) / (self.t * self.aspect) * (self.w / 2),
                self.h / 2 - (y / z) / self.t * (self.h / 2))


# ---------------------------------------------------------------- drawing
def quad(base: Image.Image, cam: SideCam, pts, top_col, bot_col=None) -> None:
    """Fill a world quad; a plain colour when bot_col is omitted."""
    screen = [cam.project(p) for p in pts]
    if any(s is None for s in screen):
        return
    mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(mask).polygon(screen, fill=255)
    if bot_col is None:
        layer = Image.new("RGBA", (W, H), (*top_col[:3], top_col[3] if len(top_col) > 3 else 255))
        base.paste(layer, (0, 0), mask)
        return
    ys = [p[1] for p in screen]
    y0, y1 = int(min(ys)), int(max(ys)) + 1
    y1 = max(y1, y0 + 2)
    grad = Image.new("RGBA", (1, y1 - y0))
    gp = grad.load()
    for i in range(grad.height):
        t = i / max(1, grad.height - 1)
        gp[0, i] = tuple(int(top_col[c] + (bot_col[c] - top_col[c]) * t) for c in range(4))
    base.paste(grad.resize((W, y1 - y0)), (0, y0), mask.crop((0, y0, W, y1)))


def billboard(base: Image.Image, cam: SideCam, path: Path, pos, height_m: float,
              flip: bool = False, tint=(1, 1, 1, 1), glow=None) -> None:
    img = Image.open(path).convert("RGBA")
    box = img.getbbox()
    if box is None:
        return
    img = img.crop(box)
    if flip:
        img = img.transpose(Image.FLIP_LEFT_RIGHT)

    anchor = np.asarray(pos, dtype=float)
    bottom = cam.project(anchor)
    top = cam.project(anchor + np.array([0.0, height_m, 0.0]))
    if bottom is None or top is None:
        return
    screen_h = abs(bottom[1] - top[1])
    if screen_h < 1:
        return
    screen_w = screen_h * (img.width / img.height)
    img = img.resize((max(1, int(screen_w)), max(1, int(screen_h))), Image.LANCZOS)
    if tint != (1, 1, 1, 1):
        arr = np.asarray(img, dtype=np.float32)
        for i, k in enumerate(tint):
            arr[..., i] *= k
        img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    x = int(bottom[0] - img.width / 2)
    y = int(bottom[1] - img.height)
    if glow is not None:
        halo = Image.new("RGBA", (img.width * 2, img.height * 2), (0, 0, 0, 0))
        hd = ImageDraw.Draw(halo)
        cx, cy = halo.width // 2, halo.height // 2
        r = int(max(img.width, img.height) * 0.45)
        for i in range(7, 0, -1):
            a = int(13 * glow[3] * (i / 7.0) ** 2)
            hd.ellipse([cx - r * i / 7, cy - r * i / 7, cx + r * i / 7, cy + r * i / 7],
                       fill=(*glow[:3], a))
        halo = halo.filter(ImageFilter.GaussianBlur(7))
        base.paste(halo, (x + img.width // 2 - halo.width // 2,
                          y + img.height - halo.height // 2), halo)
    base.paste(img, (x, y), img)


def character_at(anim: str, index: int):
    meta = json.loads((CHARACTER / f"{anim}.json").read_text())
    cw, ch = int(meta["cell_width"]), int(meta["cell_height"])
    strip = Image.open(CHARACTER / str(meta["strip"])).convert("RGBA")
    index = max(0, min(int(meta.get("frames", 1)) - 1, index))
    cell = strip.crop((index * cw, 0, (index + 1) * cw, ch))
    box = cell.getbbox()
    if box is None:
        return None, 0.0
    px = 1.9 / 188.0
    out = Path(tempfile.gettempdir()) / f"lvl_{anim}_{index}.png"
    cell.crop(box).save(out)
    return out, (box[3] - box[1]) * px


# ------------------------------------------------------------------ screen
def draw_stone_texture(base: Image.Image, cam: SideCam, texture: Image.Image,
                       x0: float, x1: float, top_y: float, bottom_y: float,
                       z: float) -> None:
    """Overlay a faint, correctly tiled flagstone pattern on a slab face."""
    points = [cam.project((x0, bottom_y, z)), cam.project((x1, bottom_y, z)),
              cam.project((x1, top_y, z)), cam.project((x0, top_y, z))]
    if any(p is None for p in points):
        return
    left = max(0, int(min(p[0] for p in points)))
    right = min(W, int(max(p[0] for p in points)) + 1)
    upper = max(0, int(min(p[1] for p in points)))
    lower = min(H, int(max(p[1] for p in points)) + 1)
    if right <= left or lower <= upper:
        return
    width, height = right - left, lower - upper
    tile_w = max(2, int(width * 4.25 / max(0.1, x1 - x0)))
    tile_h = max(2, int(height * 4.25 / max(0.1, top_y - bottom_y)))
    tile = texture.resize((tile_w, tile_h), Image.Resampling.BILINEAR).convert("RGBA")
    # Slight cool tint and restrained opacity keep the scene's authored block
    # tint and lip as the dominant read, while making the real texture legible.
    pixels = np.asarray(tile, dtype=np.float32).copy()
    pixels[..., 0] *= 0.68
    pixels[..., 1] *= 0.78
    pixels[..., 2] *= 0.96
    pixels[..., 3] = 92
    tile = Image.fromarray(np.clip(pixels, 0, 255).astype(np.uint8))
    pattern = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    for py in range(-tile_h, height, tile_h):
        for px in range(-tile_w, width, tile_w):
            pattern.alpha_composite(tile, (px, py))
    mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(mask).polygon(points, fill=255)
    crop_mask = mask.crop((left, upper, right, lower))
    base.paste(pattern, (left, upper), crop_mask)


def draw_landmark(base: Image.Image, cam: SideCam, item: dict) -> None:
    """Render a scene BoxMesh as a simple shaded 3D landmark silhouette."""
    x, y, z = item["x"], item["y"], item["z"]
    hw, hh, hd = item["w"] * 0.5, item["h"] * 0.5, item["d"] * 0.5
    x0, x1 = -hw, hw
    y0, y1 = -hh, hh
    z0, z1 = -hd, hd
    angle = item.get("rz", 0.0)
    ca, sa = math.cos(angle), math.sin(angle)

    def project(dx: float, dy: float, dz: float):
        return cam.project((x + dx * ca - dy * sa,
                            y + dx * sa + dy * ca, z + dz))

    front = [project(x0, y0, z1), project(x1, y0, z1),
             project(x1, y1, z1), project(x0, y1, z1)]
    top = [project(x0, y1, z0), project(x1, y1, z0),
           project(x1, y1, z1), project(x0, y1, z1)]
    side = [project(x1, y0, z0), project(x1, y0, z1),
            project(x1, y1, z1), project(x1, y1, z0)]
    if any(p is None for p in front + top + side):
        return
    palette = {
        "StandardMaterial3D_gate": ((23, 34, 51, 255), (39, 55, 77, 255),
                                    (14, 23, 37, 255), (69, 107, 132, 170)),
        "StandardMaterial3D_ruin": ((31, 21, 43, 255), (49, 35, 66, 255),
                                    (19, 14, 29, 255), (105, 75, 136, 165)),
        "StandardMaterial3D_spire": ((18, 33, 39, 255), (30, 52, 58, 255),
                                     (12, 23, 28, 255), (68, 123, 128, 165)),
        "StandardMaterial3D_silhouette": ((4, 6, 11, 255), (5, 8, 15, 255),
                                           (3, 4, 8, 255), (12, 18, 30, 150)),
        "StandardMaterial3D_frame_zone0": ((14, 19, 29, 255), (20, 27, 39, 255),
                                           (9, 13, 22, 255), (31, 44, 62, 165)),
        "StandardMaterial3D_frame_zone1": ((20, 15, 27, 255), (29, 22, 39, 255),
                                           (13, 10, 20, 255), (47, 33, 57, 165)),
        "StandardMaterial3D_frame_zone2": ((13, 17, 32, 255), (19, 25, 43, 255),
                                           (8, 12, 24, 255), (28, 37, 59, 165)),
        "StandardMaterial3D_frame_zone3": ((11, 21, 23, 255), (16, 30, 33, 255),
                                           (7, 15, 17, 255), (25, 46, 48, 165)),
    }
    face, top_face, side_face, edge = palette.get(
        item["material"], ((20, 27, 43, 255), (39, 50, 73, 255),
                           (12, 18, 31, 255), (74, 91, 125, 150)))
    d = ImageDraw.Draw(base)
    d.polygon(side, fill=side_face)
    d.polygon(top, fill=top_face)
    d.polygon(front, fill=face, outline=edge)


def draw_shard(base: Image.Image, cam: SideCam, item: dict) -> None:
    """Draw the authored shard box with its yaw and lean from the scene."""
    x, y, z = item["x"], item["y"], item["z"]
    cy, sy = math.cos(item["ry"]), math.sin(item["ry"])
    cz, sz = math.cos(item["rz"]), math.sin(item["rz"])

    def world(dx: float, dy: float, dz: float):
        # MeshInstance3D's relevant yaw rotates depth into visible width; the
        # final Z rotation supplies the authored lean in the side-view plane.
        yaw_x = dx * cy + dz * sy
        yaw_z = -dx * sy + dz * cy
        return (x + yaw_x * cz - dy * sz,
                y + yaw_x * sz + dy * cz,
                z + yaw_z)

    front = [cam.project(world(dx, dy, item["d"] / 2))
             for dx, dy in ((-item["w"] / 2, -item["h"] / 2),
                            (item["w"] / 2, -item["h"] / 2),
                            (item["w"] / 2, item["h"] / 2),
                            (-item["w"] / 2, item["h"] / 2))]
    side = [cam.project(world(item["w"] / 2, dy, dz))
            for dy, dz in ((-item["h"] / 2, -item["d"] / 2),
                           (-item["h"] / 2, item["d"] / 2),
                           (item["h"] / 2, item["d"] / 2),
                           (item["h"] / 2, -item["d"] / 2))]
    if any(p is None for p in front + side):
        return
    if item["material"] == "StandardMaterial3D_accent":
        fill, side_fill, outline = ((26, 74, 91, 255), (16, 42, 57, 255),
                                    (79, 153, 164, 220))
    else:
        fill, side_fill, outline = ((28, 34, 49, 255), (17, 22, 34, 255),
                                    (57, 70, 91, 190))
    draw = ImageDraw.Draw(base)
    draw.polygon(side, fill=side_fill)
    draw.polygon(front, fill=fill, outline=outline)


def draw_shrine_frame(base: Image.Image, cam: SideCam, centre_x: float,
                      ground: float, z: float, warm: bool = False) -> None:
    """Project a compact timber market stall with counter and striped canopy."""
    d = ImageDraw.Draw(base)
    wood = (75, 72, 64, 255)
    trim = (51, 51, 46, 255)
    dark, light = ((54, 39, 27, 255), (78, 59, 38, 255)) if warm else \
                  ((31, 48, 39, 255), (53, 70, 51, 255))

    def poly(points: list[tuple[float, float, float]], color: tuple,
             outline: tuple | None = None) -> None:
        projected = [cam.project(p) for p in points]
        if all(p is not None for p in projected):
            d.polygon(projected, fill=color, outline=outline)

    def box(x0: float, x1: float, y0: float, y1: float,
            z0: float, z1: float, color: tuple, top_color: tuple | None = None) -> None:
        poly([(x0,y0,z1),(x1,y0,z1),(x1,y1,z1),(x0,y1,z1)], color, trim)
        if top_color is not None:
            poly([(x0,y1,z1),(x1,y1,z1),(x1,y1,z0),(x0,y1,z0)], top_color, trim)

    # Counter box, worktop, and four visible canopy stripes.
    box(centre_x - 0.88, centre_x + 0.88, ground + 0.14, ground + 0.82,
        z - 0.12, z + 0.78, wood, trim)
    box(centre_x - 1.0, centre_x + 1.0, ground + 0.82, ground + 0.96,
        z - 0.2, z + 0.88, trim, (75, 72, 62, 255))
    for side in (-1, 1):
        x = centre_x + side * 0.87
        p0, p1 = cam.project((x, ground + 0.94, z + 0.69)), cam.project((x, ground + 2.31, z + 0.69))
        if p0 is not None and p1 is not None:
            d.line((p0, p1), fill=trim, width=3)
    # Striped hanging valance along the canopy's front edge.
    stripe_w = 0.4
    for i in range(5):
        x0 = centre_x - 1.0 + i * stripe_w
        x1 = x0 + stripe_w
        color = dark if i % 2 == 0 else light
        poly([(x0, ground + 2.04, z + 0.23), (x1, ground + 2.04, z + 0.23),
              (x1, ground + 2.4, z + 0.23), (x0, ground + 2.4, z + 0.23)], color, trim)
    # A couple of tiny wares on the counter read as stock rather than an altar.
    for side in (-1, 1):
        x = centre_x + side * 0.52
        p = cam.project((x, ground + 1.04, z + 0.28))
        if p is not None:
            r = 3
            d.ellipse((p[0]-r, p[1]-r, p[0]+r, p[1]+r),
                      fill=light, outline=(112, 105, 84, 255))


def draw_exit_gate_frame(base: Image.Image, cam: SideCam, centre_x: float,
                        ground: float, z: float) -> None:
    """Static preview of the exit's dark-stone posts, brass runes, and crown."""
    d = ImageDraw.Draw(base)
    stone = (32, 43, 60, 255)
    brass = (150, 105, 42, 255)
    left, right = centre_x - 1.27, centre_x + 1.27
    for x in (left, right):
        p0 = cam.project((x, ground + 0.08, z - 0.18))
        p1 = cam.project((x, ground + 2.65, z - 0.18))
        if p0 is not None and p1 is not None:
            d.line((p0, p1), fill=stone, width=8)
            d.line((p0[0], p0[1], p1[0], p1[1]), fill=brass, width=2)
        foot0 = cam.project((x - 0.22, ground + 0.18, z - 0.18))
        foot1 = cam.project((x + 0.22, ground + 0.18, z - 0.18))
        if foot0 is not None and foot1 is not None:
            d.line((foot0, foot1), fill=brass, width=5)
    a = cam.project((left, ground + 2.72, z - 0.18))
    b = cam.project((right, ground + 2.72, z - 0.18))
    if a is not None and b is not None:
        d.line((a, b), fill=stone, width=10)
        d.line((a[0], a[1] - 1, b[0], b[1] - 1), fill=brass, width=2)
    crown0 = cam.project((centre_x - 0.5, ground + 2.9, z + 0.08))
    crown1 = cam.project((centre_x + 0.5, ground + 2.9, z + 0.08))
    if crown0 is not None and crown1 is not None:
        d.line((crown0, crown1), fill=(194, 145, 64, 255), width=3)


def ground_of(data: dict, x: float) -> float:
    """Top of the highest solid under x, matching Level.ground_height_at()."""
    top = 0.0
    for a, b, height in data["solids"]:
        if a <= x <= b:
            top = max(top, height)
    return top


def render_screen(index: int, data: dict) -> Image.Image:
    cam = SideCam(data["cam"], centre_x=index * SCREEN_WIDTH + SCREEN_WIDTH / 2)
    base = Image.new("RGBA", (W, H), (4, 6, 14, 255))

    # Background plate: the far plate is one continuous 4608 px panorama, so
    # this screen shows its own quarter of it, mapped to the frame.
    far = Image.open(TEX / "backgrounds" / "far_plate.png").convert("RGBA")
    zone = min(ZONE_COUNT - 1, index // SCREENS_PER_ZONE)
    slice_w = far.width // ZONE_COUNT
    # Within a zone the slice pans with the screen, so a zone's three screens
    # show three different parts of the same panorama rather than repeating.
    zone_slice = far.crop((zone * slice_w, 0, (zone + 1) * slice_w, far.height))
    sub = index % SCREENS_PER_ZONE
    sub_w = zone_slice.width // SCREENS_PER_ZONE
    base.alpha_composite(
        zone_slice.crop((sub * sub_w, 0, (sub + 1) * sub_w, zone_slice.height))
        .resize((W, H), Image.LANCZOS))

    # Midground silhouettes, low and close behind the play plane.
    mid = Image.open(TEX / "backgrounds" / "mid_plate.png").convert("RGBA")
    mid_zone = mid.crop((zone * slice_w, 0, (zone + 1) * slice_w, mid.height))
    mid_slice = mid_zone.crop((sub * sub_w, 0, (sub + 1) * sub_w, mid_zone.height))
    # The mid plate sits behind the shelf at z=-24 and covers ~9 m of height
    # there, which is a band across the lower third, not the whole sky.
    mid_h = int(H * 0.34)
    mid_slice = mid_slice.resize((W, mid_h), Image.LANCZOS)
    base.alpha_composite(mid_slice, (0, int(H * 0.55)))

    # The opening arch is generated by level.gd rather than authored as a child
    # node. Mirror its four simple boxes here so camera-review sheets include it.
    if data["start_threshold"] and index == 0:
        for item in (
            {"name": "ThresholdPostLeft", "x": 0.45, "y": 1.65, "z": -2.8,
             "w": 0.6, "h": 3.3, "d": 0.52, "material": "StandardMaterial3D_gate"},
            {"name": "ThresholdPostRight", "x": 3.95, "y": 1.65, "z": -2.8,
             "w": 0.6, "h": 3.3, "d": 0.52, "material": "StandardMaterial3D_gate"},
            {"name": "ThresholdLintel", "x": 2.08, "y": 3.18, "z": -2.8,
             "w": 3.9, "h": 0.28, "d": 0.52, "rz": -0.035,
             "material": "StandardMaterial3D_gate"},
            {"name": "ThresholdBrokenStone", "x": 3.92, "y": 3.08, "z": -2.78,
             "w": 0.72, "h": 0.22, "d": 0.52, "rz": 0.24,
             "material": "StandardMaterial3D_gate"},
        ):
            draw_landmark(base, cam, item)

    # Scene-authored near-field structures: project real BoxMesh landmarks
    # before the foreground floor slabs so their bases are properly occluded.
    visible_landmarks = [m for m in data["landmarks"]
                         if index * SCREEN_WIDTH - 5 <= m["x"] <=
                         (index + 1) * SCREEN_WIDTH + 5]
    for item in sorted(visible_landmarks, key=lambda m: m["z"]):
        draw_landmark(base, cam, item)
    for mote in data["motes"]:
        if index * SCREEN_WIDTH - 2 <= mote["x"] <= (index + 1) * SCREEN_WIDTH + 2:
            billboard(base, cam, TEX / "soft_dot.png",
                      (mote["x"], mote["y"], mote["z"]), mote["pixel_size"] * 64,
                      tint=mote["tint"], glow=(80, 150, 255, 0.12))
    visible_shards = [m for m in data["shards"]
                      if index * SCREEN_WIDTH - 2 <= m["x"] <=
                      (index + 1) * SCREEN_WIDTH + 2]
    for item in sorted(visible_shards, key=lambda m: m["z"]):
        draw_shard(base, cam, item)
    # The arena rune sprites are authored as billboarded ankhs on the pillars.
    for x, y, z in data["runes"]:
        if index * SCREEN_WIDTH - 3 <= x <= (index + 1) * SCREEN_WIDTH + 3:
            billboard(base, cam, SPRITES / "ankh.png", (x, y, z), 0.0048 * 96,
                      tint=(0.55, 0.86, 1.0, 1.0), glow=(80, 190, 255, 0.22))
    for shrine_x in data["shrines"]:
        for side in (-1.0, 1.0):
            altar_x = shrine_x + side * 1.6
            if index * SCREEN_WIDTH - 2 <= altar_x <= (index + 1) * SCREEN_WIDTH + 2:
                draw_shrine_frame(base, cam, altar_x, ground_of(data, altar_x), 0.45,
                                  warm=side > 0.0)

    solid_top = {}
    for (x0, x1, top) in data["solids"]:
        if x1 < index * SCREEN_WIDTH - 4 or x0 > (index + 1) * SCREEN_WIDTH + 4:
            continue
        solid_top[round(x0, 2)] = top

    # Cliffs behind: every solid gets a slab reaching down out of frame, so the
    # level reads as rock with gaps cut into it rather than floating shelves.
    depth = 1.2
    # The visible slab sits entirely behind the play plane, so its front face is
    # at PLAY_Z and it recedes away from the camera. It can never cover the
    # character, however far down the camera tilts.
    z1 = data["play_z"]
    z0 = z1 - data["slab_size_z"]
    stone_texture = Image.open(TEX / "ground.png").convert("RGBA")
    for (x0, x1, top) in data["solids"]:
        if x1 < index * SCREEN_WIDTH - 4 or x0 > (index + 1) * SCREEN_WIDTH + 4:
            continue
        bottom = top - depth - 9.0
        # front face
        quad(base, cam, [(x0, bottom, z1), (x1, bottom, z1), (x1, top, z1), (x0, top, z1)],
             (34, 38, 50, 255), (7, 9, 14, 255))
        draw_stone_texture(base, cam, stone_texture, x0, x1, top, bottom, z1)
        # top face, lit
        quad(base, cam, [(x0, top, z0), (x1, top, z0), (x1, top, z1), (x0, top, z1)],
             (16, 19, 28, 255), (72, 84, 112, 255))
        # lip highlight
        a = cam.project((x0, top, z1))
        b = cam.project((x1, top, z1))
        if a and b:
            ImageDraw.Draw(base).line([a, b], fill=(126, 146, 184, 255), width=3)
        # strata on the front face
        for k in range(1, 5):
            yy = top - k * 0.9
            a = cam.project((x0, yy, z1))
            b = cam.project((x1, yy, z1))
            if a and b:
                ImageDraw.Draw(base).line([a, b], fill=(22, 26, 36, 255), width=2)

    # Props standing on the ground: rocks and the portal on the last screen.
    if index == SCREEN_COUNT - 1:
        gate_x = 167.0
        gate_y = ground_of(data, gate_x)
        gate_z = data["play_z"] - 0.25
        draw_exit_gate_frame(base, cam, gate_x, gate_y, gate_z)
        billboard(base, cam, SPRITES / "portal_open.png", (gate_x, gate_y, gate_z), 2.6,
                  glow=(90, 235, 255, 1.0))
    for i, (a, b, _top) in enumerate(data["solids"]):
        x = a + (b - a) * 0.5
        if index * SCREEN_WIDTH <= x <= (index + 1) * SCREEN_WIDTH:
            # Keep rubble out of the pickups' halos, as the game does: a dark
            # rock lit from 1.7 m away turns cyan and reads as a glowing box.
            near_pickup = any(
                math.dist((x, _top, -0.6), (sx, sy + 0.8, data["play_z"])) <= 2.8
                for sx, sy in [(px, ground_of(data, px) + h) for px, h in
                               data["souls"] + data["hearts"]])
            if near_pickup:
                continue
            art = ("rock_1.png", "rock_2.png", "rock_3.png")[i % 3]
            billboard(base, cam, SPRITES / art, (x, _top, -0.6), 0.9 + (i % 3) * 0.1,
                      tint=(0.62, 0.64, 0.72, 1.0))

    # Souls and hearts at the authored spots, so the preview shows the route.
    for (x, height) in data["souls"]:
        if index * SCREEN_WIDTH - 1 <= x <= (index + 1) * SCREEN_WIDTH + 1:
            ground = 0.0
            for (a, b, top) in data["solids"]:
                if a <= x <= b:
                    ground = max(ground, top)
            billboard(base, cam, SPRITES / "soul.png", (x, ground + height, data["play_z"]), 0.55,
                      glow=(90, 235, 255, 1.0))
    for (x, height) in data["hearts"]:
        if index * SCREEN_WIDTH - 1 <= x <= (index + 1) * SCREEN_WIDTH + 1:
            ground = 0.0
            for (a, b, top) in data["solids"]:
                if a <= x <= b:
                    ground = max(ground, top)
            billboard(base, cam, SPRITES / "heart.png", (x, ground + height, data["play_z"]), 0.5,
                      glow=(255, 80, 110, 1.0))

    # The waves, as the director composed them. This replaced an evenly spaced
    # "mid-chase" row of hounds: the loop is now four rooms that each hold one
    # group, so the preview should show the groups where they actually are.
    waves = [(2, 0), (3, 1), (4, 2), (6, 3)]
    for count, swift in waves:
        arena_x = data["arenas"][waves.index((count, swift))]
        for k in range(count):
            # Rebuild the director's placement: far edge of the room, staggered
            # inward, and from behind once the group has a swift hound in it.
            side = -1.0 if k % 2 else 1.0
            x = arena_x + side * max(0.9, (7.0 - k * 0.55))
            if not (index * SCREEN_WIDTH <= x <= (index + 1) * SCREEN_WIDTH):
                continue
            ground = 0.0
            for (a, b, top) in data["solids"]:
                if a <= x <= b:
                    ground = max(ground, top)
            is_swift = k >= count - swift
            billboard(base, cam, SPRITES / "hound.png",
                      (x, ground, data["play_z"]), 0.95, flip=True,
                      glow=(255, 70, 40, 0.7) if is_swift else (255, 120, 60, 0.45))

    # Shrines: the two altars, drawn where level.tscn puts them.
    for shrine_x in data["shrines"]:
        if not (index * SCREEN_WIDTH - 2 <= shrine_x <= (index + 1) * SCREEN_WIDTH + 2):
            continue
        ground = 0.0
        for (a, b, top) in data["solids"]:
            if a <= shrine_x <= b:
                ground = max(ground, top)
        billboard(base, cam, SPRITES / "ankh.png", (shrine_x - 1.6, ground + 1.28, 1.02), 0.34,
                  glow=(90, 190, 118, 0.32))
        billboard(base, cam, SPRITES / "ankh.png", (shrine_x + 1.6, ground + 1.28, 1.02), 0.34,
                  glow=(207, 150, 82, 0.32))

    # Arena markers: a hairline and the room number, so the sheet reads as a
    # plan of the fight rather than as scenery.
    for i, arena_x in enumerate(data["arenas"]):
        if not (index * SCREEN_WIDTH <= arena_x <= (index + 1) * SCREEN_WIDTH):
            continue
        ground = 0.0
        for (a, b, top) in data["solids"]:
            if a <= arena_x <= b:
                ground = max(ground, top)
        d = ImageDraw.Draw(base)
        try:
            f = ImageFont.truetype(
                "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 14)
            p0 = cam.project((arena_x, ground + 3.1, 0.6))
            if p0:
                d.text((p0[0] - 34, p0[1]), f"WAVE {i + 1}", font=f,
                       fill=(255, 210, 150, 210))
        except OSError:
            pass

    # The player on the first screen, mid-run.
    if index == 0:
        tex, fig_h = character_at("run", 3)
        if tex is not None:
            billboard(base, cam, tex, (3.2, 0.0, data["play_z"]), fig_h,
                      glow=(255, 140, 100, 0.5))

    # Screen-edge frame pieces sit in front of the play plane, but their
    # authored screen-space projection stays above the upper band or below the
    # boots/platform band. The HUD is a CanvasLayer and remains on top in-game.
    for item in data["foreground"]:
        if index * SCREEN_WIDTH - 8 <= item["x"] <= (index + 1) * SCREEN_WIDTH + 8:
            draw_landmark(base, cam, item)

    # Screen label, faint.
    d = ImageDraw.Draw(base)
    try:
        f = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 16)
        d.text((16, H - 30), f"SCREEN {index + 1} / 4   x {index * 14}"
                             f"..{(index + 1) * 14} m", font=f, fill=(255, 255, 255, 60))
    except OSError:
        pass
    return base.convert("RGB")


def main() -> None:
    data = level_numbers()
    print(f"solids: {len(data['solids'])}, "
          f"camera: eye {data['cam']['eye_height']} m, {data['cam']['distance']} m back, "
          f"{data['cam']['pitch']} deg, fov {data['cam']['fov']}")
    screens = [render_screen(i, data) for i in range(SCREEN_COUNT)]
    half_w, half_h = W // 2, H // 2
    cols = 3
    rows = (SCREEN_COUNT + cols - 1) // cols
    sheet = Image.new("RGB", (half_w * cols, half_h * rows), (0, 0, 0))
    for i, s in enumerate(screens):
        sheet.paste(s.resize((half_w, half_h), Image.LANCZOS),
                    ((i % cols) * half_w, (i // cols) * half_h))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(OUT)
    print(f"wrote {OUT.relative_to(ROOT)}  {sheet.width}x{sheet.height}")


if __name__ == "__main__":
    main()
