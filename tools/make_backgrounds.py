#!/usr/bin/env python3
"""Generate placeholder background plates for the four-screen side-scroller.

These are deliberately placeholders: flat silhouettes and gradients, each screen
given a different palette so the player can read progress along the corridor by
colour alone. Replace them with final art and nothing in the engine changes —
the plates are plain textures on two quads (far and mid).

    python3 tools/make_backgrounds.py

Writes:
    assets/placeholders/textures/backgrounds/far_plate.png   4 screens, one continuous panorama
    assets/placeholders/textures/backgrounds/mid_plate.png   rock silhouettes, transparent above
    assets/placeholders/textures/backgrounds/cliff_strip.png the cliff face under the corridor

Every run produces identical bytes. check_generators.py enforces that, because
an asset here is committed and the generator is the thing that has to agree with
it - if the two can drift, nobody can say which one the game is drawn from.
"""

from __future__ import annotations

import math
import random
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "placeholders" / "textures" / "backgrounds"

## 12 screens at 1152 px = 13824 px, one continuous plate. PIL's default
## decompression-bomb guard rejects anything over ~89 Mpx, and 13824x648 is only
## 9 Mpx, so no guard needs lifting.
W = 13824
SCREENS_PER_ZONE = 3
ZONE_WIDTH = 1152 * SCREENS_PER_ZONE
H_FAR = 648       # matches the game's 16:9 frame
H_MID = 968       # matches a 200x14 m quad at the same pixel density as the far plate
SCREEN = 1152

FONT_DIR = Path("/usr/share/fonts/truetype/dejavu")


def font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont | None:
    name = "DejaVuSans-Bold.ttf" if bold else "DejaVuSans.ttf"
    path = FONT_DIR / name
    return ImageFont.truetype(str(path), size) if path.exists() else None


# --------------------------------------------------------------------- helpers
def vertical_gradient(size: tuple[int, int], top: tuple[int, int, int],
                      bottom: tuple[int, int, int]) -> Image.Image:
    w, h = size
    col = np.zeros((h, 1, 3), dtype=np.uint8)
    for y in range(h):
        t = y / max(1, h - 1)
        for c in range(3):
            col[y, 0, c] = int(top[c] + (bottom[c] - top[c]) * t)
    return Image.fromarray(np.repeat(col, w, axis=1), "RGB")


def ridge(rng: random.Random, width: int, base_y: int, amplitude: int,
          roughness: float = 0.55) -> list[tuple[int, int]]:
    """A horizon line that looks like broken rock rather than noise."""
    points: list[tuple[int, int]] = []
    step = 24
    y = float(base_y)
    for x in range(0, width + step, step):
        y += rng.uniform(-amplitude, amplitude) * roughness
        y = max(base_y - amplitude * 1.6, min(base_y + amplitude, y))
        # occasional spike: a finger of rock
        if rng.random() < 0.07:
            points.append((x, int(y - rng.uniform(amplitude * 1.2, amplitude * 3.4))))
        points.append((x, int(y)))
    return points


def ridge_polygon(points: list[tuple[int, int]], width: int, height: int) -> list:
    return points + [(width, height), (0, height)]


def stars(draw: ImageDraw.ImageDraw, rng: random.Random, width: int, height: int,
          density: float, tint=(210, 226, 255)) -> None:
    for _ in range(int(width * height / 5000 * density)):
        x = rng.uniform(0, width)
        y = rng.uniform(0, height)
        r = rng.uniform(0.6, 1.9)
        a = int(rng.uniform(28, 140))
        draw.ellipse([x, y, x + r, y + r], fill=(*tint, a))


def glow(base: Image.Image, cx: float, cy: float, radius: float,
         colour: tuple[int, int, int], strength: int = 42) -> None:
    halo = Image.new("RGBA", (int(radius * 2), int(radius * 2)), (0, 0, 0, 0))
    d = ImageDraw.Draw(halo)
    steps = 12
    for i in range(steps, 0, -1):
        r = radius * i / steps
        a = int(strength * (1.0 - i / steps) ** 1.4 + 3)
        d.ellipse([radius - r, radius - r, radius + r, radius + r], fill=(*colour, a))
    halo = halo.filter(ImageFilter.GaussianBlur(radius * 0.12))
    base.alpha_composite(halo, (int(cx - radius), int(cy - radius)))


# ---------------------------------------------------------------- far plate
# One zone per screen: palette and silhouette language change together, so the
# four screens are distinguishable at a glance.
ZONES = (
    {   # screen 1 — the shelf, open night
        "name": "SHELF",
        "sky": ((6, 9, 20), (34, 48, 78)),
        "far": (16, 22, 38),
        "near": (9, 12, 21),
        "rim": (74, 96, 140),
        "glow": (86, 132, 210),
        "stars": 1.0,
        "moon": True,
    },
    {   # screen 2 — the hounds' ground, ember horizon
        "name": "EMBER",
        "sky": ((8, 7, 16), (72, 32, 34)),
        "far": (30, 18, 26),
        "near": (13, 9, 14),
        "rim": (150, 84, 66),
        "glow": (206, 78, 52),
        "stars": 0.45,
        "moon": False,
    },
    {   # screen 3 — the ruins, indigo
        "name": "RUINS",
        "sky": ((5, 6, 18), (44, 36, 84)),
        "far": (24, 20, 48),
        "near": (10, 9, 22),
        "rim": (108, 96, 168),
        "glow": (128, 104, 224),
        "stars": 0.8,
        "moon": False,
    },
    {   # screen 4 — the portal, cold cyan light
        "name": "PORTAL",
        "sky": ((5, 12, 22), (26, 74, 92)),
        "far": (16, 40, 52),
        "near": (8, 16, 24),
        "rim": (104, 196, 214),
        "glow": (86, 226, 240),
        "stars": 0.35,
        "moon": False,
    },
)


def build_zone(zone: dict, rng: random.Random) -> Image.Image:
    """One three-screen zone of backdrop, drawn in its own local coordinates."""
    W_ = ZONE_WIDTH
    img = vertical_gradient((W_, H_FAR), *zone["sky"]).convert("RGBA")
    d = ImageDraw.Draw(img)

    stars(d, rng, W_, int(H_FAR * 0.62), zone["stars"])

    if zone["moon"]:
        mx, my = W_ * 0.18, H_FAR * 0.24
        glow(img, mx, my, 200, zone["glow"], 24)
        d = ImageDraw.Draw(img)
        d.ellipse([mx - 30, my - 30, mx + 30, my + 30], fill=(228, 236, 251, 255))
        # cloud band across the moon, so it is not a bare circle
        veil = Image.new("RGBA", (W_, H_FAR), (0, 0, 0, 0))
        vd = ImageDraw.Draw(veil)
        vd.ellipse([mx - 210, my + 4, mx + 150, my + 46], fill=(30, 40, 64, 120))
        img.alpha_composite(veil.filter(ImageFilter.GaussianBlur(10)))
        d = ImageDraw.Draw(img)

    # Horizon glow: the zone's identity colour, low and wide.
    glow(img, W_ * 0.5, H_FAR * 0.74, 420, zone["glow"], 30)
    d = ImageDraw.Draw(img)

    # Four ridge layers, far to near, each darker: cheap atmospheric depth.
    layers = (
        (0.60, 30, 0.55, zone["far"], 0.55),
        (0.68, 26, 0.65, zone["far"], 0.78),
        (0.77, 22, 0.75, zone["near"], 0.92),
        (0.86, 16, 0.85, zone["near"], 1.0),
    )
    rims = []
    for (base, amp, rough, colour, dim) in layers:
        pts = ridge(rng, W_, int(H_FAR * base), amp, rough)
        shade = tuple(int(c * dim) for c in colour)
        d.polygon(pts + [(W_, H_FAR), (0, H_FAR)], fill=(*shade, 255))
        rims.append(pts)

    # Architecture, standing on the third ridge so it sits in the scene.
    if zone["name"] in ("RUINS", "PORTAL"):
        base_y = int(H_FAR * 0.78)
        for k in range(18):
            ax = 60 + k * 185 + rng.randint(-34, 34)
            w = rng.randint(34, 62)
            top = base_y - rng.randint(90, 220)
            d.rectangle([ax, top, ax + w, base_y], fill=(*zone["near"], 255))
            if zone["name"] == "RUINS":
                d.arc([ax - 40, top - 46, ax + w + 40, top + 80], 180, 360,
                      fill=(*zone["near"], 255), width=12)
            else:
                d.polygon([(ax - 10, top), (ax + w + 10, top),
                           (ax + w // 2, top - rng.randint(30, 74))],
                          fill=(*zone["near"], 255))

    # Rim light along the nearest ridge only: one highlight, not a halo on all.
    rim = Image.new("RGBA", (W_, H_FAR), (0, 0, 0, 0))
    ImageDraw.Draw(rim).line(rims[-1], fill=(*zone["rim"], 210), width=2)
    img.alpha_composite(rim.filter(ImageFilter.GaussianBlur(1.0)))
    return img


def build_far_plate() -> Image.Image:
    plate = Image.new("RGBA", (W, H_FAR), (0, 0, 0, 255))
    fade = 150                     # px of crossfade on each zone boundary

    for index, zone in enumerate(ZONES):
        x0 = index * ZONE_WIDTH
        tile = build_zone(zone, random.Random(1000 + index))

        # Build a mask that fades this zone out at any edge shared with a
        # neighbour, so the four palettes dissolve into each other instead of
        # butting up against a hard line at every screen boundary.
        alpha = np.full((H_FAR, ZONE_WIDTH), 255, dtype=np.uint8)
        ramp = np.linspace(0, 255, fade)
        if index > 0:
            alpha[:, :fade] = np.tile(ramp, (H_FAR, 1))
        if index < len(ZONES) - 1:
            alpha[:, ZONE_WIDTH - fade:] = np.tile(ramp[::-1], (H_FAR, 1))
        tile.putalpha(Image.fromarray(alpha, "L"))
        plate.alpha_composite(tile, (x0, 0))

    # No labels baked in: the zone names live in the ZONES table, and text in
    # a plate would show up in game.

    # Scrim along the bottom: sprites and the shelf always read against it.
    scrim = Image.new("RGBA", (W, H_FAR), (0, 0, 0, 0))
    sd = ImageDraw.Draw(scrim)
    for i in range(140):
        a = int(135 * (i / 140) ** 1.5)
        sd.rectangle([0, H_FAR - 140 + i, W, H_FAR - 140 + i + 1], fill=(2, 3, 7, a))
    plate.alpha_composite(scrim)
    return plate


# ---------------------------------------------------------------- mid plate
def build_mid_plate() -> Image.Image:  # noqa: C901
    """Cave mouth silhouettes close behind the play plane. Transparent above."""
    plate = Image.new("RGBA", (W, H_MID), (0, 0, 0, 0))
    d = ImageDraw.Draw(plate)
    rng = random.Random(77)

    # Floor band the silhouettes stand on.
    base_band = int(H_MID * 0.16)
    d.rectangle([0, H_MID - base_band, W, H_MID], fill=(7, 9, 15, 255))

    # Masses, not spikes: a silhouette needs to be at least as wide as it is
    # tall or the strip reads as a row of teeth. Widths scale with the plate
    # height so this stays true if H_MID changes again.
    x = -60
    while x < W + 60:
        w = rng.randint(int(H_MID * 0.40), int(H_MID * 1.35))
        h = rng.randint(int(H_MID * 0.20), int(H_MID * 0.62))
        top = H_MID - base_band - h
        # a broken, stepped top rather than a clean triangle
        ridge_pts = [(x, H_MID - base_band)]
        steps = 4
        for i in range(steps):
            seg = w / steps
            face_x = x + seg * (i + 0.5)
            face_y = top + rng.randint(0, int(h * 0.22))
            ridge_pts.append((face_x, face_y))
            ridge_pts.append((x + seg * (i + 1), face_y + rng.randint(0, 26)))
        ridge_pts.append((x + w, H_MID - base_band))
        d.polygon(ridge_pts, fill=(6, 8, 13, 255))
        # rim light down the left edge, the only thing separating it from the sky
        d.line([(x + 2, H_MID - base_band), (x + 2, top + rng.randint(6, 30))],
               fill=(38, 46, 66, 190), width=3)
        x += w + rng.randint(int(H_MID * 0.05), int(H_MID * 0.22))

    # Faint haze pooling at the base so it meets the shelf softly.
    haze = Image.new("RGBA", (W, H_MID), (0, 0, 0, 0))
    hd = ImageDraw.Draw(haze)
    for i in range(60):
        hd.rectangle([0, H_MID - int(H_MID * 0.28) + i, W, H_MID - int(H_MID * 0.28) + i + 1],
                     fill=(60, 82, 124, 2))
    plate.alpha_composite(haze.filter(ImageFilter.GaussianBlur(6)))

    return plate


## The cliff directly below the corridor. It exists because the chasm wall was
## borrowing the mid plate's bottom band, and that band is a SOLID FILL: below
## plate row 772 it is one colour to the bottom edge, so a wall built from it is
## a smooth ramp with no rock in it at all. The fix is not a UV window on art
## that has nothing in it - it is art that has something in it.
##
## Rows, not metres. At the plates' 69.12 px/m this is 3.99 m, which is what the
## camera needs with a little to spare: at 29.6 deg the frame's bottom edge sits
## at world y -7.44 on the wall's own plane, and the top hides at -3.45, so 3.99
## covers it with 0.07 m to spare rather than the 0.5 m that left the first
## version short the moment the lens was widened.
##
## Getting this wrong is quiet: an earlier 3.20 m strip covered the frame at
## 26 deg and stopped 20 px short at 29.6 deg, which check_backdrop.py caught as
## "the corridor floats above 3% of every frame".
H_CLIFF = 276


def build_cliff_strip(zone: dict) -> Image.Image:
    """A band of cliff face, opaque, with a lit top edge and detail below.

    The palette follows the zone it belongs to, so the wall under the corridor
    belongs to the same place as the mountains behind it. What it must NOT be is
    flat: the whole point of this texture is that it has vertical relief, so a
    slow tilt of the surface is drawn as horizontal striations of varying
    brightness rather than one gradient.
    """
    strip = Image.new("RGBA", (W, H_CLIFF), (*zone["near"], 255))
    d = ImageDraw.Draw(strip)
    # A stable seed. `hash()` on a string is randomised per PROCESS in Python 3,
    # so seeding from it would have produced a different texture on every run -
    # the generated asset would never match what was committed, and a rebuild
    # would silently change the game's art. Summing the name is stable, if dull.
    seed = 311 + sum(ord(c) for c in zone["name"])
    rng = random.Random(seed)
    dark = zone["near"]
    rim = zone["rim"]
    mid_c = tuple(int(v * 1.5) + 4 for v in dark)

    # Vertical relief: columns of the cliff catch the light differently. A
    # blocky, per-column brightness jitter reads as a face turned away in
    # places, which is what makes it climbable rather than painted on.
    column = 0
    while column < W:
        w = rng.randint(30, 140)
        lift = rng.uniform(-0.35, 0.9)
        col = tuple(max(0, min(255, int(c * (1.0 + lift)))) for c in mid_c)
        d.rectangle([column, 0, column + w, H_CLIFF], fill=(*col, 255))
        column += w

    # Horizontal strata, brightest just under the lip and fading down.
    for i in range(26):
        y = int(H_CLIFF * (i / 26.0) ** 1.4)
        shade = max(0, int(46 * (1.0 - i / 26.0) ** 2))
        d.rectangle([0, y, W, y + rng.randint(1, 3)],
                    fill=(min(255, mid_c[0] + shade),
                          min(255, mid_c[1] + shade),
                          min(255, mid_c[2] + shade), 255))

    # Cracks: short dark strokes, more of them near the top where the face is
    # broken. These are the only thing at this scale with high contrast, and
    # contrast is what stops the band reading as empty.
    for _ in range(900):
        x = rng.randrange(W)
        y = int(H_CLIFF * rng.random() ** 0.6)
        ln = rng.randint(8, 60)
        d.line([(x, y), (x + rng.randint(-6, 6), y + ln)],
               fill=(*dark, 255), width=rng.randint(1, 3))

    # The lit lip along the top, where the floor above catches the sky.
    d.rectangle([0, 0, W, 2], fill=(*rim, 255))
    d.rectangle([0, 2, W, 5],
                fill=(*tuple(int(c * 0.55) for c in rim), 255))

    # The foot darkens into the bottom of the world.
    for i in range(H_CLIFF - 40, H_CLIFF):
        f = (i - (H_CLIFF - 40)) / 40.0
        row = Image.new("RGBA", (W, 1), (*dark, int(255 * f * 0.8)))
        strip.alpha_composite(row, (0, i))
    return strip


def build_cliff_plate() -> Image.Image:
    """Four zone palettes across one strip, cut at the same column boundaries
    as the panorama so the wall under a zone is that zone's rock."""
    out = Image.new("RGBA", (W, H_CLIFF), (0, 0, 0, 0))
    per = W // len(ZONES)
    for index, zone in enumerate(ZONES):
        part = build_cliff_strip(zone)
        x0 = index * per
        x1 = W if index == len(ZONES) - 1 else (index + 1) * per
        out.paste(part.crop((x0, 0, x1, H_CLIFF)), (x0, 0))
    return out


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    far = build_far_plate()
    far.save(OUT / "far_plate.png", optimize=True)
    mid = build_mid_plate()
    mid.save(OUT / "mid_plate.png", optimize=True)
    cliff = build_cliff_plate()
    cliff.save(OUT / "cliff_strip.png", optimize=True)
    for path in (OUT / "far_plate.png", OUT / "mid_plate.png",
                 OUT / "cliff_strip.png"):
        img = Image.open(path)
        print(f"wrote {path.relative_to(ROOT)}  {img.width}x{img.height}  "
              f"{path.stat().st_size / 1024:.0f} KB")


if __name__ == "__main__":
    main()
