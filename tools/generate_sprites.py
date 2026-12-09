#!/usr/bin/env python3
"""Generate the 2D PNG art for SINNERMAN: RUN (2.5D build).

The game is a real 3D scene (Camera3D looking down at a rock shelf) with
2D sprites standing in it as camera-facing "billboards":

    assets/placeholders/sprites/*.png    -> billboards: player, hound, rock, soul, heart, portal
    assets/placeholders/textures/*.png   -> ground tiling, sea tiling, edge fade, vignette, particle maps

Everything is drawn procedurally with Pillow, so there are no third-party
art assets in the repo and every pixel can be regenerated / tweaked here.

Usage:
    pip install --break-system-packages Pillow
    python3 tools/generate_sprites.py

Godot imports the PNGs on first open; re-run this any time you want to
change the art, then re-import in Godot.
"""

from __future__ import annotations

import math
import random
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SPRITES = ROOT / "assets" / "placeholders" / "sprites"
TEXTURES = ROOT / "assets" / "placeholders" / "textures"

# Palette (matches the in-game lighting / UI).
CLOAK = (36, 26, 58, 255)
CLOAK_LIGHT = (78, 62, 124, 255)
CLOAK_RIM = (168, 196, 255, 255)
SKIN = (232, 220, 198, 255)
EYE_RED = (255, 42, 42, 255)
EYE_GLOW = (255, 150, 130, 255)
HOUND_DARK = (30, 26, 40, 255)
HOUND_MID = (62, 55, 76, 255)
CYAN = (70, 230, 255, 255)
GOLD = (255, 212, 96, 255)
ROCK_DARK = (40, 44, 54, 255)
ROCK_MID = (66, 72, 86, 255)
ROCK_LIGHT = (104, 112, 128, 255)


# --------------------------------------------------------------------------
# helpers
# --------------------------------------------------------------------------
def new_layer(size: tuple[int, int]) -> Image.Image:
    return Image.new("RGBA", size, (0, 0, 0, 0))


def glow(layer: Image.Image, radius: float, strength: float = 1.0) -> Image.Image:
    """Bloom: blur the alpha and tint it by the existing colours."""
    blurred = layer.filter(ImageFilter.GaussianBlur(radius))
    if strength != 1.0:
        alpha = blurred.getchannel("A").point(lambda a: int(min(255, a * strength)))
        blurred.putalpha(alpha)
    return Image.alpha_composite(blurred, layer)


def radial_glow(size: int, color: tuple[int, int, int], power: float = 2.2) -> Image.Image:
    """A soft round glow used for soul / portal / eye light."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = img.load()
    center = (size - 1) / 2.0
    for y in range(size):
        for x in range(size):
            d = math.hypot(x - center, y - center) / center
            if d >= 1.0:
                continue
            a = (1.0 - d) ** power
            px[x, y] = (color[0], color[1], color[2], int(255 * a))
    return img


def hash_noise(x: int, y: int, seed: int = 0) -> float:
    n = math.sin(x * 127.1 + y * 311.7 + seed * 74.7) * 43758.5453
    return n - math.floor(n)


def smooth_noise(x: float, y: float, seed: int = 0) -> float:
    xi, yi = math.floor(x), math.floor(y)
    xf, yf = x - xi, y - yi
    u = xf * xf * (3 - 2 * xf)
    v = yf * yf * (3 - 2 * yf)
    a = hash_noise(xi, yi, seed)
    b = hash_noise(xi + 1, yi, seed)
    c = hash_noise(xi, yi + 1, seed)
    d = hash_noise(xi + 1, yi + 1, seed)
    return (a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v


def fbm(x: float, y: float, seed: int = 0, octaves: int = 4) -> float:
    total, amp, freq, norm = 0.0, 1.0, 1.0, 0.0
    for i in range(octaves):
        total += smooth_noise(x * freq, y * freq, seed + i * 13) * amp
        norm += amp
        amp *= 0.5
        freq *= 2.0
    return total / norm


def save(img: Image.Image, folder: Path, name: str) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / name
    img.save(path, "PNG", optimize=True)
    print(f"  wrote {path.relative_to(ROOT)}  ({img.width}x{img.height})")


def ell(draw: ImageDraw.ImageDraw, scale: float, cx: float, cy: float,
        rx: float, ry: float, fill) -> None:
    """Draw an ellipse given in 192-px design coordinates."""
    draw.ellipse([(cx - rx) * scale, (cy - ry) * scale,
                  (cx + rx) * scale, (cy + ry) * scale], fill=fill)


def trim(img: Image.Image) -> Image.Image:
    box = img.getbbox()
    return img.crop(box) if box else img


# --------------------------------------------------------------------------
# player: the Sinnerman, hooded, seen from the front
# --------------------------------------------------------------------------
def make_player(size: int = 192) -> Image.Image:
    s = size / 192.0
    body = new_layer((size, size))
    d = ImageDraw.Draw(body)

    def p(x: float, y: float) -> tuple[float, float]:
        return (x * s, y * s)

    # Cloak: a wide bell shape with a ragged bottom edge.
    cloak_pts = [(96, 26), (128, 40), (150, 78), (164, 140), (170, 176),
                 (150, 182), (128, 172), (108, 184), (86, 174), (62, 184),
                 (44, 172), (24, 178), (28, 132), (44, 74), (66, 38)]
    d.polygon([p(*pt) for pt in cloak_pts], fill=CLOAK)
    # Shoulders / arms hint.
    d.polygon([p(*pt) for pt in [(56, 70), (34, 96), (30, 150), (46, 152), (60, 112)]], fill=CLOAK)
    d.polygon([p(*pt) for pt in [(136, 70), (158, 96), (162, 150), (146, 152), (132, 112)]], fill=CLOAK)
    # Cloak folds.
    for x0, x1 in ((70, 62), (96, 96), (122, 130)):
        d.line([p(x0, 84), p(x1 - 6, 168)], fill=CLOAK_LIGHT, width=int(5 * s))
    # Hood: big rounded peak over the face.
    d.polygon([p(*pt) for pt in [(96, 12), (126, 26), (140, 56), (128, 82),
                                 (96, 92), (64, 82), (52, 56), (66, 26)]], fill=CLOAK)
    d.polygon([p(*pt) for pt in [(96, 20), (118, 32), (126, 54), (114, 72),
                                 (96, 78), (78, 72), (66, 54), (74, 32)]], fill=CLOAK_LIGHT)
    # Face in the hood shadow.
    d.ellipse([p(74, 40)[0], p(74, 40)[1], p(118, 80)[0], p(118, 80)[1]], fill=(12, 8, 18, 255))
    d.ellipse([p(79, 46)[0], p(79, 46)[1], p(113, 78)[0], p(113, 78)[1]], fill=SKIN)
    # Eyes: two red coals.
    for ex in (90, 104):
        d.ellipse([p(ex - 5, 58)[0], p(ex - 5, 58)[1], p(ex + 5, 67)[0], p(ex + 5, 67)[1]], fill=EYE_RED)
    # Rim light on the hood and shoulders (cool moonlight from the left).
    d.line([p(*pt) for pt in [(66, 26), (52, 56), (64, 82), (44, 140)]],
           fill=CLOAK_RIM, width=int(4 * s))
    d.line([p(*pt) for pt in [(96, 12), (126, 26), (140, 56)]],
           fill=CLOAK_RIM, width=int(4 * s))
    d.line([p(*pt) for pt in [(44, 140), (30, 168)]], fill=(120, 146, 200, 200), width=int(2 * s))
    # Hands: pale, so the silhouette reads at small size.
    d.ellipse([p(24, 146)[0], p(24, 146)[1], p(46, 168)[0], p(46, 168)[1]], fill=SKIN)
    d.ellipse([p(146, 146)[0], p(146, 146)[1], p(168, 168)[0], p(168, 168)[1]], fill=SKIN)

    # Eye glow layer (composited after blur so the coals stay sharp).
    eyes = new_layer((size, size))
    ed = ImageDraw.Draw(eyes)
    for ex in (90, 104):
        ed.ellipse([p(ex - 6, 57)[0], p(ex - 6, 57)[1], p(ex + 6, 68)[0], p(ex + 6, 68)[1]], fill=EYE_GLOW)
    out = glow(eyes, 7 * s, 1.2)
    out = Image.alpha_composite(new_layer((size, size)), body)
    out = Image.alpha_composite(out, glow(body, 2.5 * s, 0.6).filter(ImageFilter.GaussianBlur(1)))
    out.alpha_composite(glow(eyes, 8 * s, 1.5))
    return trim(out)


# --------------------------------------------------------------------------
# hound: a low, long hellhound with burning eyes
# --------------------------------------------------------------------------
def make_hound(size: int = 256) -> Image.Image:
    """A low, lean hellhound in profile, facing left."""
    s = size / 256.0
    img = new_layer((size, size))
    d = ImageDraw.Draw(img)

    def p(x: float, y: float) -> tuple[float, float]:
        return (x * s, y * s)

    def poly(pts, fill):
        d.polygon([p(*pt) for pt in pts], fill=fill)

    def ell2(cx, cy, rx, ry, fill):
        d.ellipse([p(cx - rx, cy - ry)[0], p(cy * 0 + cy - ry)[1],
                   p(cx + rx, cy + ry)[0], p(cx + rx, cy + ry)[1]], fill=fill)

    def circle(cx: float, cy: float, r: float, fill) -> None:
        d.ellipse([(cx - r) * s, (cy - r) * s, (cx + r) * s, (cy + r) * s], fill=fill)

    def leg(x0: float, y0: float, x1: float, fill) -> None:
        # Tapered leg: hip -> paw.
        w0, w1 = 11.0, 6.5
        poly([(x0 - w0 / 2, y0), (x0 + w0 / 2, y0),
              (x1 + w1 / 2, 206), (x1 - w1 / 2, 206)], fill)
        d.ellipse([(x1 - 10) * s, 198 * s, (x1 + 12) * s, 212 * s], fill=fill)

    # Tail: raised, whipping back.
    d.line([p(196, 128), p(222, 104), p(236, 92)], fill=HOUND_DARK, width=int(13 * s), joint="curve")
    d.line([p(232, 88), p(240, 96)], fill=HOUND_DARK, width=int(8 * s))

    # Far legs (darker), then near legs.
    leg(84, 150, 74, (10, 9, 15, 255))
    leg(168, 148, 180, (10, 9, 15, 255))

    # Body: chest -> barrel -> haunch, one continuous silhouette.
    poly([(58, 150), (56, 122), (70, 108), (104, 100), (146, 102),
          (176, 112), (188, 134), (182, 156), (150, 166), (104, 166), (72, 160)], HOUND_MID)
    circle(72, 132, 27, HOUND_MID)     # chest
    circle(172, 132, 30, HOUND_MID)    # haunch
    circle(172, 132, 30, HOUND_MID)

    # Back highlight, then belly shadow.
    poly([(78, 110), (106, 103), (144, 105), (172, 114), (172, 120),
          (140, 114), (104, 112), (80, 118)], (54, 50, 72, 255))
    poly([(66, 152), (100, 160), (146, 162), (180, 154), (176, 166),
          (140, 174), (100, 172), (70, 164)], (22, 20, 30, 255))

    # Near legs (slightly lighter than the body so they read at small size).
    leg(96, 152, 92, HOUND_MID)
    leg(158, 150, 166, HOUND_MID)

    # Shoulder hump spikes (short, three, only over the shoulders).
    for sx, h in ((104, 18), (120, 24), (136, 15)):
        poly([(sx, 102), (sx + 7, 102 - h), (sx + 15, 102)], HOUND_DARK)
        d.line([( (sx + 7) * s, (102 - h + 2) * s), ((sx + 7) * s, 100 * s)],
               fill=(176, 192, 226, 150), width=max(1, int(1.4 * s)))

    # Neck: thick, sloping up from the chest.
    poly([(60, 104), (48, 86), (72, 78), (92, 92), (92, 106)], HOUND_MID)
    poly([(60, 104), (50, 88), (40, 92), (46, 112), (58, 118)], HOUND_MID)

    # Head: skull + muzzle wedge.
    poly([(44, 86), (30, 78), (12, 84), (6, 100), (16, 112), (38, 116), (52, 104)], HOUND_DARK)
    poly([(10, 92), (-12, 99), (-14, 110), (4, 117), (20, 110)], HOUND_DARK)
    # Brow ridge highlight.
    poly([(24, 82), (42, 86), (44, 94), (26, 90)], (52, 48, 66, 255))
    # Ears, swept back.
    poly([(30, 80), (26, 48), (46, 74)], HOUND_DARK)
    poly([(44, 82), (52, 52), (64, 82)], HOUND_DARK)
    # Eye socket + coal.
    circle(22, 96, 8, (8, 7, 12, 255))
    # Open jaw with teeth.
    poly([(-8, 110), (8, 114), (24, 118), (10, 124), (-10, 118)], (6, 5, 10, 255))
    for tx in (-4, 1, 6, 11, 16):
        poly([(tx, 112), (tx + 2.6, 112), (tx + 1.3, 106.5)], (196, 194, 186, 235))
    # Nostril.
    circle(-9, 101, 2.0, (6, 6, 10, 255))

    # Moonlit rim along the spine and skull: this is what makes the
    # silhouette readable against dark stone.
    d.line([p(56, 116), p(74, 106), p(108, 99), p(146, 102), p(176, 112)],
           fill=(178, 198, 238, 235), width=max(2, int(3.0 * s)))
    d.line([p(46, 88), p(30, 79), p(14, 84)], fill=(140, 158, 196, 190),
           width=max(1, int(1.8 * s)))
    d.line([p(40, 92), p(28, 48)], fill=(120, 138, 176, 120), width=max(1, int(1.4 * s)))
    # Fur strokes on the body.
    rnd = random.Random(34)
    for _ in range(40):
        x = rnd.uniform(70, 186)
        y = rnd.uniform(110, 158)
        d.line([p(x, y), p(x + rnd.uniform(-6, 6), y + rnd.uniform(4, 10))],
               fill=(36, 32, 48, 100), width=max(1, int(1.5 * s)))

    # Embers rising off the back (thin wisps, not blobs).
    for i in range(10):
        rnd = random.Random(i * 331 + 17)
        x = rnd.uniform(96, 168)
        y = rnd.uniform(62, 96)
        for k in range(3):
            r = rnd.uniform(0.9, 2.4) * (1.0 - k * 0.22)
            circle(x + k * rnd.uniform(-2, 2), y - k * rnd.uniform(5, 9), r,
                   (150, 52, 60, 70 - k * 18))

    # Ember glow leaking from the jaw, visible at thumbnail size.
    for i in range(6):
        rnd = random.Random(i * 71 + 3)
        ell(d, s, rnd.uniform(-2, 14), rnd.uniform(110, 124), rnd.uniform(1.5, 3.2),
            rnd.uniform(1.2, 2.4), (255, 110, 50, 70))
    # Tail tip ember.
    ell(d, s, 238, 90, 3.0, 3.0, (255, 120, 60, 130))

    # Burning eyes (sharp coals).
    eyes = new_layer((size, size))
    ed = ImageDraw.Draw(eyes)
    ed.ellipse([19 * s, 93 * s, 25 * s, 99 * s], fill=(255, 84, 40, 255))
    ed.ellipse([20.5 * s, 94.5 * s, 23.5 * s, 97.5 * s], fill=(255, 226, 180, 255))

    out = Image.alpha_composite(new_layer((size, size)), glow(img, 2.2 * s, 0.45))
    out.alpha_composite(glow(eyes, 14 * s, 2.0))
    return trim(out)


# --------------------------------------------------------------------------
# rock: chunky boulder with a moonlit top facet
# --------------------------------------------------------------------------
def make_rock(size: int = 192, seed: int = 7) -> Image.Image:
    s = size / 192.0
    rnd = random.Random(seed)
    img = new_layer((size, size))
    d = ImageDraw.Draw(img)

    def p(x: float, y: float) -> tuple[float, float]:
        return (x * s, y * s)

    base = [(28, 150), (24, 110), (46, 76), (86, 58), (128, 62), (160, 92), (170, 132), (152, 164), (104, 176), (56, 172)]

    def jitter(pts, amount):
        return [(x + rnd.uniform(-amount, amount), y + rnd.uniform(-amount, amount)) for x, y in pts]

    d.polygon([p(*pt) for pt in jitter(base, 5)], fill=ROCK_MID)
    # Darker side facet (right).
    d.polygon([p(*pt) for pt in [(128, 62), (160, 92), (170, 132), (152, 164), (120, 150), (126, 100)]], fill=ROCK_DARK)
    # Moonlit top facet.
    d.polygon([p(*pt) for pt in [(46, 76), (86, 58), (128, 62), (126, 100), (88, 96), (56, 100)]], fill=ROCK_LIGHT)
    # Cracks.
    for _ in range(5):
        x0 = rnd.uniform(40, 160)
        y0 = rnd.uniform(80, 150)
        pts = [(x0, y0)]
        for _ in range(3):
            x0 += rnd.uniform(-16, 16)
            y0 += rnd.uniform(4, 18)
            pts.append((x0, y0))
        d.line([p(*pt) for pt in pts], fill=ROCK_DARK, width=max(1, int(2 * s)))
    # Moss / wet sheen.
    for _ in range(18):
        r = rnd.uniform(2, 6)
        ell(d, s, rnd.uniform(36, 164), rnd.uniform(70, 176), r, r * 0.8,
            (52, 84, 78, rnd.randint(60, 140)))
    return trim(img)


# --------------------------------------------------------------------------
# soul: a wisp of light (the thing you collect)
# --------------------------------------------------------------------------
def make_soul(size: int = 192) -> Image.Image:
    s = size / 192.0
    img = new_layer((size, size))
    d = ImageDraw.Draw(img)

    def p(x: float, y: float) -> tuple[float, float]:
        return (x * s, y * s)

    # Torn, flame-like silhouette.
    body_pts = [(96, 24), (116, 52), (110, 72), (128, 92), (124, 128),
                (100, 158), (96, 168), (80, 150), (60, 124), (64, 96),
                (78, 74), (72, 52)]
    d.polygon([p(*pt) for pt in body_pts], fill=(120, 226, 255, 210))
    # Inner core.
    d.polygon([p(*pt) for pt in [(96, 52), (108, 82), (102, 112), (96, 138),
                                 (86, 116), (82, 88), (88, 66)]], fill=(238, 252, 255, 255))
    # Little orbiting motes.
    for mx, my, mr in ((48, 62, 4), (140, 74, 3), (60, 140, 3), (136, 132, 5), (44, 110, 2)):
        ell(d, s, mx, my, mr, mr, (200, 246, 255, 220))

    out = new_layer((size, size))
    out.alpha_composite(glow(img, 16 * s, 1.4))
    out.alpha_composite(glow(img, 6 * s, 1.0))
    out.alpha_composite(img)
    return trim(out)


# --------------------------------------------------------------------------
# heart: the heal pickup
# --------------------------------------------------------------------------
def heart_points(cx: float, cy: float, scale: float) -> list[tuple[float, float]]:
    pts = []
    for i in range(120):
        t = math.tau * i / 120.0
        x = 16 * math.sin(t) ** 3
        y = -(13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t))
        pts.append((cx + x * scale, cy + y * scale))
    return pts


def make_heart(size: int = 192) -> Image.Image:
    s = size / 192.0
    img = new_layer((size, size))
    d = ImageDraw.Draw(img)
    d.polygon([(x * s, y * s) for x, y in heart_points(96, 100, 3.4)], fill=(255, 62, 84, 255))
    d.polygon([(x * s, y * s) for x, y in heart_points(96, 100, 2.3)], fill=(255, 120, 132, 255))
    d.ellipse([74 * s, 70 * s, 92 * s, 86 * s], fill=(255, 210, 214, 220))
    out = new_layer((size, size))
    out.alpha_composite(glow(img, 12 * s, 1.2))
    out.alpha_composite(img)
    return trim(out)


# --------------------------------------------------------------------------
# portal: a stone arch with a doorway of light (closed = dark stone)
# --------------------------------------------------------------------------
def make_portal_pair(size: int = 320) -> tuple[Image.Image, Image.Image]:
    """A closed seal and an open, animated-looking energy membrane.

    The physical obsidian/brass surround is modeled in exit_portal.tscn; these
    billboards are only the surface inside that frame, not a second arch.
    """
    s = size / 320.0
    box = [62 * s, 38 * s, 258 * s, 286 * s]
    radius = int(18 * s)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius=radius, fill=255)

    closed = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    closed_px = closed.load()
    cx, cy = 160 * s, 162 * s
    for y in range(size):
        for x in range(size):
            if mask.getpixel((x, y)) == 0:
                continue
            r = math.hypot(x - cx, y - cy) / (150 * s)
            band = (1.0 + math.cos(r * 18.0)) * 0.5
            closed_px[x, y] = (8 + int(9 * band), 11 + int(12 * band),
                               24 + int(26 * band), 255)
    cd = ImageDraw.Draw(closed)
    cd.rounded_rectangle(box, radius=radius, outline=(57, 79, 112, 235), width=max(2, int(3*s)))
    # A quiet, sealed sigil: a dormant ring and seven dim stars.
    cd.ellipse([105*s, 107*s, 215*s, 217*s], outline=(42, 62, 94, 210), width=max(2, int(3*s)))
    for i in range(7):
        a = math.tau * i / 7.0 - math.pi / 2
        x, y = cx + math.cos(a) * 54 * s, cy + math.sin(a) * 54 * s
        rr = 3.2 * s
        cd.ellipse([x-rr, y-rr, x+rr, y+rr], fill=(85, 123, 177, 235))
    cd.line([(130*s, 162*s), (160*s, 146*s), (190*s, 162*s)], fill=(34, 54, 82, 190), width=max(1, int(2*s)))

    opened = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    opx = opened.load()
    for y in range(size):
        for x in range(size):
            if mask.getpixel((x, y)) == 0:
                continue
            dx, dy = (x - cx) / s, (y - cy) / s
            radius_px = math.hypot(dx, dy)
            angle = math.atan2(dy, dx)
            flow = math.sin(angle * 4.0 + radius_px * 0.055)
            vein = max(0.0, 1.0 - abs(flow - 0.72) / 0.36)
            core = max(0.0, 1.0 - radius_px / 72.0)
            edge = min(1.0, radius_px / 150.0)
            red = int(15 + 34 * (0.5 + 0.5 * flow) + 48 * core)
            green = int(20 + 48 * vein + 160 * core + 15 * edge)
            blue = int(57 + 95 * vein + 128 * core + 35 * edge)
            opx[x, y] = (min(255, red), min(255, green), min(255, blue), 255)
    od = ImageDraw.Draw(opened)
    # A set of offset spiral filaments suggests motion even in the still frame;
    # portal_surface.gdshader gives them a slow UV drift in-game.
    for arm, color in enumerate(((94, 238, 255, 230), (177, 122, 255, 210),
                                 (73, 179, 255, 190))):
        pts = []
        phase = arm * math.tau / 3.0
        for step in range(260):
            t = step / 259.0
            a = phase + t * math.tau * 1.55
            r = (8 + 88 * t) * s
            pts.append((cx + math.cos(a) * r, cy + math.sin(a) * r * 0.92))
        od.line(pts, fill=color, width=max(2, int((4 - arm) * s)), joint="curve")
    # Luminous core and an off-axis golden aperture, like a destination glimpsed
    # through deep water rather than a flat doorway pasted inside another one.
    od.ellipse([128*s, 128*s, 192*s, 192*s], fill=(78, 221, 248, 210))
    od.ellipse([138*s, 138*s, 182*s, 182*s], fill=(245, 224, 159, 255))
    od.ellipse([146*s, 143*s, 176*s, 173*s], fill=(255, 248, 215, 255))
    od.rounded_rectangle(box, radius=radius, outline=(83, 229, 255, 235), width=max(2, int(4*s)))
    opened.putalpha(ImageChops.multiply(opened.getchannel("A"), mask))

    out_closed = new_layer((size, size))
    out_closed.alpha_composite(glow(closed, 3 * s, 0.25))
    out_closed.alpha_composite(closed)

    halo = radial_glow(size, (72, 177, 255), power=2.1)
    halo.putalpha(halo.getchannel("A").point(lambda a: int(a * 0.32)))
    out_open = new_layer((size, size))
    out_open.alpha_composite(halo)
    out_open.alpha_composite(glow(opened, 8 * s, 0.95))
    out_open.alpha_composite(opened)
    return trim(out_closed), trim(out_open)

# --------------------------------------------------------------------------
# ground: tileable wet rock shelf
# --------------------------------------------------------------------------
def make_ground_tile(size: int = 512, seed: int = 21) -> Image.Image:
    """Wet stone flagstones, deliberately low-contrast: the 3D lighting and
    the billboards should be the interesting part, not the floor."""
    cells = 4
    cell = size // cells
    img = Image.new("RGBA", (size, size), (30, 34, 46, 255))
    px = img.load()
    rnd = random.Random(seed)

    # Each slab gets its own slight tone, like real uneven flagstones.
    tones = [[1.0 + (hash_noise(ix, iy, seed) - 0.5) * 0.22 for ix in range(cells)]
             for iy in range(cells)]
    # Slow wet banding across the whole tile (seamless: uses wrapped noise).
    for y in range(size):
        iy = min(cells - 1, y // cell)
        for x in range(size):
            ix = min(cells - 1, x // cell)
            n = fbm(x / 96.0, y / 96.0, seed + 7, 3)
            n2 = fbm(x / 22.0, y / 22.0, seed + 23, 2)
            v = 31.0 + 11.0 * n + 4.5 * n2 + rnd.uniform(-1.6, 1.6)
            v *= tones[iy][ix]
            px[x, y] = (int(v * 0.92), int(v * 1.0), int(v * 1.18), 255)

    d = ImageDraw.Draw(img, "RGBA")
    # Seams, wrapping, with a hairline bevel catching the moonlight.
    # Offset by half a cell so the *tile border* falls inside a slab and no
    # dark seam line ends up aligned with the mesh UV origin.
    for i in range(cells + 1):
        s = i * cell + cell // 2
        for off in (-size, 0, size):
            d.line([(s + off, -size), (s + off, size * 2)], fill=(10, 12, 18, 200), width=2)
            d.line([(s + off + 2, -size), (s + off + 2, size * 2)], fill=(54, 62, 82, 70), width=1)
            d.line([(-size, s + off), (size * 2, s + off)], fill=(10, 12, 18, 200), width=2)
            d.line([(-size, s + off + 2), (size * 2, s + off + 2)], fill=(54, 62, 82, 70), width=1)

    # Sparse grit.
    for _ in range(70):
        x, y = rnd.uniform(0, size), rnd.uniform(0, size)
        r = rnd.uniform(1.0, 2.2)
        d.point((x, y), fill=(130, 146, 172, rnd.randint(14, 34)))
        if r > 1.6:
            d.point((x + 1, y), fill=(130, 146, 172, 12))
    # A couple of cracks, short and faint.
    for _ in range(5):
        x0, y0 = rnd.uniform(0, size), rnd.uniform(0, size)
        pts = [(x0, y0)]
        for _ in range(4):
            x0 += rnd.uniform(-10, 10)
            y0 += rnd.uniform(8, 26)
            pts.append((x0, y0))
        d.line(pts, fill=(12, 14, 20, 120), width=1)
    return img


def make_sea_tile(size: int = 512, seed: int = 5) -> Image.Image:
    """Deep, moonlit water. Seamless because the glints wrap."""
    img = Image.new("RGBA", (size, size), (5, 11, 24, 255))
    px = img.load()
    for y in range(size):
        for x in range(size):
            n = fbm(x / 70.0, y / 40.0, seed, 3)
            v = 0.5 + 0.5 * n
            px[x, y] = (int(6 + 10 * v), int(14 + 22 * v), int(30 + 40 * v), 255)
    d = ImageDraw.Draw(img, "RGBA")
    rnd = random.Random(seed)
    for _ in range(160):
        x = rnd.uniform(0, size)
        y = rnd.uniform(0, size)
        w = rnd.uniform(26, 90)
        h = rnd.uniform(1.5, 3.5)
        col = (rnd.randint(50, 90), rnd.randint(100, 150), rnd.randint(160, 210),
               rnd.randint(14, 40))
        for dx in (-size, 0, size):
            for dy in (-size, 0, size):
                d.ellipse([x + dx, y + dy, x + dx + w, y + dy + h], fill=col)
    return img.filter(ImageFilter.GaussianBlur(0.6))


# --------------------------------------------------------------------------
# edge fade: soft alpha gradient used where the shelf meets the sea
# --------------------------------------------------------------------------
# --------------------------------------------------------------------------
# vignette + soft particle maps
# --------------------------------------------------------------------------
def make_vignette(w: int = 576, h: int = 324) -> Image.Image:
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = img.load()
    cx, cy = (w - 1) / 2.0, (h - 1) / 2.0
    max_d = math.hypot(cx, cy)
    for y in range(h):
        for x in range(w):
            d = math.hypot(x - cx, y - cy) / max_d
            a = max(0.0, (d - 0.45) / 0.55) ** 1.8
            px[x, y] = (0, 0, 6, int(210 * a))
    return img.filter(ImageFilter.GaussianBlur(2))


def make_soft_dot(size: int = 64, power: float = 1.8) -> Image.Image:
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = img.load()
    c = (size - 1) / 2.0
    for y in range(size):
        for x in range(size):
            d = math.hypot(x - c, y - c) / c
            if d < 1.0:
                px[x, y] = (255, 255, 255, int(255 * (1.0 - d) ** power))
    return img


def make_smoke_cloud(size: int = 128, seed: int = 3) -> Image.Image:
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = img.load()
    for y in range(size):
        for x in range(size):
            n = fbm(x / 26.0, y / 26.0, seed, 4)
            d = math.hypot(x - size / 2, y - size / 2) / (size / 2)
            a = max(0.0, (n - 0.35) * 1.8) * max(0.0, 1.0 - d) ** 1.3
            px[x, y] = (255, 255, 255, int(255 * min(1.0, a)))
    return img.filter(ImageFilter.GaussianBlur(2))


def make_ankh_note(size: int = 96) -> Image.Image:
    """A little ankh, used as a title accent for the menu."""
    img = new_layer((size, size))
    d = ImageDraw.Draw(img)
    d.ellipse([30, 14, 66, 50], outline=GOLD, width=7)
    d.line([(48, 50), (48, 84)], fill=GOLD, width=8)
    d.line([(26, 60), (70, 60)], fill=GOLD, width=7)
    return img


# --------------------------------------------------------------------------
# cliff face: a seamless block of sea-rock used for the diorama walls
# --------------------------------------------------------------------------
def make_cliff_tile(size: int = 256, seed: int = 12) -> Image.Image:
    """Seamless sea-cliff masonry: the arena sits on a raised rock shelf and
    these blocks form its visible sides."""
    img = Image.new("RGBA", (size, size), (24, 27, 36, 255))
    px = img.load()
    rnd = random.Random(seed)
    rows = 4
    rh = size // rows
    for r in range(rows):
        offset = (r % 2) * (size // 8)
        cols = 3
        cw = size // cols
        for c in range(cols):
            x0 = c * cw + offset
            tone = 0.82 + hash_noise(r, c, seed) * 0.34
            for y in range(r * rh, (r + 1) * rh):
                for dx in range(cw):
                    x = (x0 + dx) % size
                    n = fbm(x / 18.0, y / 18.0, seed + r, 3) * 0.5 + rnd.uniform(-0.04, 0.04)
                    v = (30 + 26 * n) * tone
                    px[x, y] = (int(v * 0.95), int(v * 1.0), int(v * 1.12), 255)
    d = ImageDraw.Draw(img, "RGBA")
    # Mortar joints (wrap horizontally and vertically).
    for r in range(rows):
        for off in (0, size):
            d.line([(-size, r * rh + off), (size * 2, r * rh + off)], fill=(9, 11, 16, 230), width=3)
        offset = (r % 2) * (size // 8)
        for c in range(3):
            x = c * (size // 3) + offset
            for off in (-size, 0, size):
                d.line([(x + off, r * rh), (x + off, (r + 1) * rh)], fill=(9, 11, 16, 230), width=3)
    # Wet streaks running down the face.
    for _ in range(26):
        x = rnd.uniform(0, size)
        w = rnd.uniform(1, 4)
        y0 = rnd.uniform(0, size)
        y1 = y0 + rnd.uniform(20, 90)
        d.line([(x, y0), (x + rnd.uniform(-4, 4), y1)], fill=(30, 52, 60, rnd.randint(20, 60)),
               width=int(w))
    # Lichen / salt bloom specks.
    for _ in range(120):
        x, y = rnd.uniform(0, size), rnd.uniform(0, size)
        r = rnd.uniform(1, 3.5)
        d.ellipse([x, y, x + r, y + r], fill=(70, 92, 78, rnd.randint(20, 60)))
    return img.filter(ImageFilter.GaussianBlur(0.4))


# --------------------------------------------------------------------------
# cliff cap: the lit rim where the shelf meets the wall top
# --------------------------------------------------------------------------
def make_cliff_cap(size: int = 128) -> Image.Image:
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = img.load()
    for y in range(size):
        t = y / (size - 1)
        a = int(255 * (1.0 - t) ** 1.3)
        for x in range(size):
            shade = 78 - int(38 * t)
            px[x, y] = (int(shade * 0.9), int(shade * 1.0), int(shade * 1.15), a)
    return img


def main() -> None:
    print("SINNERMAN: RUN — generating 2D billboard art")
    save(make_player(), SPRITES, "player.png")
    save(make_hound(), SPRITES, "hound.png")
    for i in range(3):
        save(make_rock(seed=11 + i * 7), SPRITES, f"rock_{i + 1}.png")
    save(make_soul(), SPRITES, "soul.png")
    save(make_heart(), SPRITES, "heart.png")
    closed, opened = make_portal_pair()
    save(closed, SPRITES, "portal_closed.png")
    save(opened, SPRITES, "portal_open.png")
    save(make_ankh_note(), SPRITES, "ankh.png")

    save(make_ground_tile(), TEXTURES, "ground.png")
    save(make_cliff_tile(), TEXTURES, "cliff.png")
    save(make_cliff_cap(), TEXTURES, "cliff_cap.png")
    save(make_sea_tile(), TEXTURES, "sea.png")
    save(make_vignette(), TEXTURES, "vignette.png")
    save(make_soft_dot(), TEXTURES, "soft_dot.png")
    save(make_smoke_cloud(), TEXTURES, "smoke.png")
    print("done.")


if __name__ == "__main__":
    main()
