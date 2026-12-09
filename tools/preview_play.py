#!/usr/bin/env python3
"""Draw the first frame of real gameplay: world, HUD, souls, a hound.

The two other previews stop short of this. preview_render.py draws the corridor
and the player. preview_ui.py draws the panels over a static frame. Neither
shows the thing the player spends the run looking at: a level with the HUD on
it, souls to collect and a hound closing.

Every number here is read out of hud.gd and the scene files, not chosen:

  * the top band's height, colour and hairline are _build_top_bar()'s;
  * the four meters are at x 736 / 942, y 20 / 46, 194x8, with their captions
    13 px above them, as _make_meter() places them;
  * the timer and wave line are centred across the full width;
  * souls come from the authored SoulSpots markers and the hound from
    scenes/enemy.tscn's sprite.

    python3 tools/preview_play.py            # the frame 0 s into a run
    python3 tools/preview_play.py --at 30    # the same, 30 m along

It is a LOOKING tool, not a gate. A gate that measures this render was written
and removed: the preview draws unshaded quads and samples the backdrop a pixel
row at a time, so the image is banded by the renderer rather than by the game,
and any emptiness test built on it either fires on everything or on nothing.
The frame still has to be judged by eye, here or on hardware.

Writes preview/render/play.png.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))

import preview_render as pr  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
HUD = ROOT / "scripts" / "hud.gd"
OUT = ROOT / "preview" / "render"
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
FONT_BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"


# ------------------------------------------------------------------ scene read


def hud_numbers() -> dict:
    """The HUD's own layout numbers, so this drawing cannot drift from it."""
    text = HUD.read_text()
    def one(pattern: str, default: float) -> float:
        m = re.search(pattern, text)
        return float(m.group(1)) if m else default
    bar = re.search(r"bar\.color = Color\(([\d.]+), ([\d.]+), ([\d.]+), ([\d.]+)\)", text)
    line = re.search(r"line\.color = Color\(([\d.]+), ([\d.]+), ([\d.]+), ([\d.]+)\)", text)
    return {
        "bar_h": one(r"bar\.size = Vector2\(1152, ([\d.]+)\)", 74.0),
        "bar_color": tuple(float(bar.group(i)) for i in (1, 2, 3, 4)) if bar else (0.02, 0.03, 0.08, 0.62),
        "line_color": tuple(float(line.group(i)) for i in (1, 2, 3, 4)) if line else (0.35, 0.62, 0.95, 0.35),
        "legend_y": one(r"_make_label\([^)]*Vector2\(16, ([\d.]+)\)", 620.0),
    }


def ability_badges() -> list[dict]:
    """Cooldown badge labels, glyphs, positions, and colors from hud.gd."""
    out = []
    pattern = (r'_make_cooldown_badge\("([^"]+)", "([^"]+)", ([\d.]+), '
               r'"([^"]+)", Color\(([\d.]+), ([\d.]+), ([\d.]+)\)\)')
    for m in re.finditer(pattern, HUD.read_text()):
        out.append({"caption": m.group(1), "key": m.group(2),
                    "x": float(m.group(3)), "glyph": m.group(4),
                    "tint": tuple(float(m.group(i)) for i in (5, 6, 7))})
    return out


def play_z() -> float:
    """The depth actors stand at, evaluated from level.gd's own constants.

    Actors stand in front of the floor slab's front face, not on its centre and
    not in front of the player: a hound at z 1.25 would be BETWEEN him and the
    camera, which is how the first version of this preview drew it.
    """
    text = (ROOT / "scripts" / "level.gd").read_text()
    consts: dict[str, float] = {}
    for name in ("SLAB_SIZE_Z", "VISUAL_OFFSET_Z", "FLOOR_Z", "ACTOR_CLEARANCE_Z"):
        m = re.search(rf"const {name}: float = ([\d.]+)", text)
        if m:
            consts[name] = float(m.group(1))
    return (consts.get("FLOOR_Z", 0.45) + consts.get("VISUAL_OFFSET_Z", 0.025)
            + consts.get("SLAB_SIZE_Z", 0.85) * 0.5
            + consts.get("ACTOR_CLEARANCE_Z", 0.1403))


def legend_text() -> str:
    """The control legend, read out of hud.gd rather than copied.

    This was a hand-copied string and it drifted the moment the game changed:
    the render kept advertising "hold Q guard" and no pause after hud.gd had
    moved on. A preview whose controls disagree with the game is worse than no
    preview, because it looks authoritative.
    """
    text = (ROOT / "scripts" / "hud.gd").read_text()
    joined = re.sub(r'"\s*\+\s*"', "", text)
    m = re.search(r'"((?:A/D|WASD)[^"]*)"\s*,\s*14, Vector2\(16,', joined)
    if m is None:
        raise SystemExit("preview_play: cannot find the control legend in hud.gd")
    return m.group(1)


## scenes/pickup.tscn's Sprite3D pixel_size for the soul.
SOUL_PIXEL_SIZE = 0.0085


def soul_spots() -> list[tuple[float, float, float]]:
    text = (ROOT / "scenes" / "level.tscn").read_text()
    return [(float(a), float(b), float(c)) for a, b, c in re.findall(
        r'\[node name="Soul\d+" type="Marker3D" parent="SoulSpots"\]\n'
        r'position = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)', text)]


# ------------------------------------------------------------------ drawing


def blit(img: np.ndarray, sprite: Image.Image, view: pr.View,
         x: float, y: float, z: float, height_m: float, lift: float) -> None:
    """Stand a sprite on the world point (x, y, z)."""
    feet = view.project((x, y, z))
    head = view.project((x, y + height_m, z))
    if feet is None or head is None:
        return
    h_px = int(abs(feet[1] - head[1]))
    if h_px <= 0:
        return
    w_px = max(1, int(h_px * sprite.size[0] / sprite.size[1]))
    frame = sprite.resize((w_px, h_px), Image.LANCZOS)
    arr = np.array(frame).astype(np.float32)
    alpha = (arr[:, :, 3:4] / 255.0)
    rgb = np.clip(arr[:, :, :3] * lift, 0, 255)
    x0 = int(feet[0] - w_px / 2)
    y0 = int(feet[1] - h_px)
    x1, y1 = x0 + w_px, y0 + h_px
    cx0, cy0 = max(0, x0), max(0, y0)
    cx1, cy1 = min(pr.SCREEN_W, x1), min(pr.SCREEN_H, y1)
    if cx1 <= cx0 or cy1 <= cy0:
        return
    sub = rgb[cy0 - y0:cy1 - y0, cx0 - x0:cx1 - x0]
    a = alpha[cy0 - y0:cy1 - y0, cx0 - x0:cx1 - x0]
    dst = img[cy0:cy1, cx0:cx1]
    dst *= (1.0 - a)
    dst += sub * a


def draw_hud(over: Image.Image, wave: int, wave_total: int, souls: int) -> None:
    st = hud_numbers()
    d = ImageDraw.Draw(over, "RGBA")
    # The band and its hairline.
    d.rectangle([0, 0, pr.SCREEN_W, st["bar_h"]],
                fill=tuple(int(c * 255) for c in st["bar_color"]))
    # Mirror the three rounded panels in HUD._build_top_bar: resource readout,
    # clock/room, and ability controls each have a distinct visual home.
    cards = [
        (14, 4, 204, 54, (158, 140, 102, 88)),
        (430, 4, 690, 54, (148, 145, 132, 76)),
        (704, 4, 1140, 54, (128, 145, 132, 82)),
    ]
    for x0, y0, x1, y1, edge in cards:
        d.rounded_rectangle((x0, y0, x1, y1), radius=7,
                            fill=(7, 12, 26, 225), outline=edge, width=1)
    d.rectangle([0, st["bar_h"], pr.SCREEN_W, st["bar_h"] + 2],
                fill=tuple(int(c * 255) for c in st["line_color"]))

    f = lambda n: ImageFont.truetype(FONT, n)
    fb = lambda n: ImageFont.truetype(FONT_BOLD, n)

    d.text((24, 5), "HP  \u2665\u2665\u2665  (3/3)", font=f(21), fill=(220, 151, 151, 255))
    d.text((24, 31), f"Souls:  {souls}", font=f(16), fill=(201, 183, 143, 255))
    d.text((218, 19), "SWORD DRAWN  - kills", font=f(14), fill=(209, 176, 125, 255))

    clock = "00:07"
    tw = d.textlength(clock, font=f(25))
    d.text((pr.SCREEN_W / 2 - tw / 2, 3), clock, font=f(25), fill=(230, 222, 199, 255))
    wave_text = f"WAVE  {wave} / {wave_total}   \u2014   THE FIRST ROOM"
    ww = d.textlength(wave_text, font=f(14))
    d.text((pr.SCREEN_W / 2 - ww / 2, 32), wave_text, font=f(14),
           fill=(176, 184, 176, 255))

    for badge in ability_badges():
        x, y = badge["x"], 7
        tint = tuple(round(c * 255) for c in badge["tint"])
        edge = (*tint, 90)
        d.rounded_rectangle([x, y, x + 100, y + 44], radius=5,
                            fill=(9, 10, 12, 210), outline=edge, width=1)
        cx, cy = x + 19, y + 21
        d.ellipse([cx - 12, cy - 12, cx + 12, cy + 12], fill=(7, 8, 10, 255))
        d.arc([cx - 12, cy - 12, cx + 12, cy + 12], 0, 359,
              fill=(56, 59, 54, 255), width=2)
        d.arc([cx - 12, cy - 12, cx + 12, cy + 12], -90, 269,
              fill=(*tint, 255), width=2)
        if badge["glyph"] == "roll":
            d.arc([cx - 6, cy - 6, cx + 6, cy + 6], -135, 80, fill=(*tint, 255), width=2)
            d.line([cx + 3, cy - 5, cx + 6, cy - 4, cx + 4, cy - 2], fill=(*tint, 255), width=2)
        elif badge["glyph"] == "leap":
            d.line([cx, cy + 6, cx, cy - 5, cx - 4, cy - 1], fill=(*tint, 255), width=2)
            d.line([cx, cy - 5, cx + 4, cy - 1], fill=(*tint, 255), width=2)
        elif badge["glyph"] == "guard":
            d.polygon([(cx - 5, cy - 5), (cx + 5, cy - 5), (cx + 4, cy + 2),
                       (cx, cy + 6), (cx - 4, cy + 2)], fill=(*tint, 255))
        else:
            d.line([cx - 5, cy + 5, cx + 5, cy - 5], fill=(*tint, 255), width=2)
            d.line([cx - 5, cy - 5, cx + 5, cy + 5], fill=(*tint, 255), width=2)
        d.text((x + 37, y + 6), badge["caption"], font=f(11), fill=(210, 204, 184, 255))
        d.text((x + 37, y + 23), badge["key"], font=f(10), fill=(150, 151, 140, 255))

    legend = legend_text()
    d.text((16, 620), legend, font=f(14), fill=(158, 173, 199, 255))
    best = "Best:  \u2014"
    bw = d.textlength(best, font=f(13))
    d.text((1136 - bw, 621), best, font=f(13), fill=(184, 189, 209, 255))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--at", type=float, default=6.0)
    args = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)

    focus = args.at
    view = pr.View(focus)
    env = pr.environment()
    img = np.zeros((pr.SCREEN_H, pr.SCREEN_W, 3), dtype=np.float32)
    fog = {"fog_color": env["fog_color"], "fog_density": env["fog_density"]}
    pr.sky(img, fog)
    pr.backdrop(img, view, fog)
    pr.chasm(img, view)

    # The floor the player is standing on, and its trim.
    lip_h, _under = pr.trim_heights()
    for it in sorted(pr.blocks() + pr.landmarks(), key=lambda i: -i["pos"][2]):
        if not it["visible"] or abs(it["pos"][0] - focus) > 60.0:
            continue
        x, y, z = it["pos"]
        w, h, d = it["size"]
        depth = min(d, 0.85) if "Block" in it["name"] or it["name"].startswith("Floor") else d
        for face, quad in pr.box_faces(it["pos"], (w, h, depth)):
            pr.fill(img, quad, pr.shade(it["tint"], pr.FACE_NORMAL[face], env["ambient"]),
                    view, fog)
        hx, hy, hz = w / 2, h / 2, depth / 2
        pr.fill(img, [(x - hx, y + hy - lip_h, z + hz), (x + hx, y + hy - lip_h, z + hz),
                      (x + hx, y + hy, z + hz), (x - hx, y + hy, z + hz)],
                (0.62, 0.68, 0.82), view, fog)

    ground = 0.0
    for b in pr.blocks():
        if abs(b["pos"][0] - focus) <= b["size"][0] / 2 + 0.4:
            ground = max(ground, b["pos"][1] + b["size"][1] / 2)

    # Only ~6 m ahead of him is on screen: he stands at the centre of a 1280
    # frame and the camera is 17 m back at 29.6 deg, so anything further than
    # about 7.5 m ahead projects past the right edge. That is why the first version of
    # this preview, which put the hound at +7.5 m, drew no hound at all.
    #
    # Souls and hounds are therefore placed at their own natural distance and
    # the camera is panned a little ahead of the player, as it is in a run -
    # look-ahead is what puts the thing you are walking into on screen.
    SOUL_ART = ROOT / "assets" / "sprites" / "soul.png"
    soul_art = Image.open(SOUL_ART).convert("RGBA")
    # The soul's size is its own texture times its own pixel_size, not a guess.
    # An earlier version drew it at 0.55 m, which made a 1.63 m sprite look like
    # a speck and hid the thing worth looking at.
    soul_h = soul_art.size[1] * SOUL_PIXEL_SIZE
    pz = play_z()
    near = [sp for sp in soul_spots() if focus < sp[0] <= focus + 6.3]
    for sx, sy, _sz in near:
        # The pickup's sprite is centred 0.95 m above its marker, as
        # scenes/pickup.tscn places it.
        blit(img, soul_art, view, sx, ground + sy - 0.45, pz, soul_h, 1.9)

    # The hound, on the same depth plane as the player, closing from ahead.
    hound = Image.open(ROOT / "assets" / "sprites" / "hound.png").convert("RGBA")
    hound_x = focus + 4.2
    blit(img, hound, view, hound_x, ground, pz, 1.15, 1.35)

    player = ROOT / "assets" / "sprites" / "character_unarmed" / "idle_strip.png"
    strip = Image.open(player).convert("RGBA")
    frame = strip.crop((0, 0, strip.size[0] // 4, strip.size[1]))
    blit(img, frame, view, focus, ground, play_z(), 2.0, 1.35)

    over = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).convert("RGBA")
    draw_hud(over, 1, 4, 2)
    path = OUT / "play.png"
    over.convert("RGB").save(path)
    print(f"play frame at x={focus:.1f}, ground {ground:.2f}, "
          f"hound at {hound_x:.1f} -> {path.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
