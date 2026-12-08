#!/usr/bin/env python3
"""Draw the start screen, so the first thing a player sees can be looked at.

tools/preview_render.py draws the WORLD. This draws the OVERLAY on top of it:
the panel's box, its border, its copy wrapped at the real column width with a
real font, and its button, using the dimensions scripts/hud.gd actually sets.

It is the same stand-in the world preview is: an approximation, honest about
what it cannot show (Godot's own font metrics, the theme's antialiasing, the
button's hover state). It exists because the start panel is the first thing
anyone sees and every decision about it had been made blind.

    python3 tools/preview_ui.py

Writes preview/render/ui_start.png, over the world render at the same size.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
HUD = ROOT / "scripts" / "hud.gd"
PROJECT = ROOT / "project.godot"
OUT = ROOT / "preview" / "render"

FONT_DIR = Path("/usr/share/fonts/truetype/dejavu")
## Godot's default font is not DejaVu, so every string here is drawn with the
## real metrics of an available font and treated as an estimate.
BODY_PT = 18
TITLE_PT = 36
BUTTON_PT = 22


def window() -> tuple[int, int]:
    text = PROJECT.read_text()
    w = re.search(r"window/size/viewport_width=(\d+)", text)
    h = re.search(r"window/size/viewport_height=(\d+)", text)
    return (int(w.group(1)) if w else 1152, int(h.group(1)) if h else 648)


def panel_style() -> dict:
    """The stylebox numbers off hud.gd, so the drawing cannot drift from it."""
    text = HUD.read_text()
    bg = re.search(r"style\.bg_color = Color\(([\d.]+), ([\d.]+), ([\d.]+), ([\d.]+)\)", text)
    border = re.search(r"style\.border_color = Color\(([\d.]+), ([\d.]+), ([\d.]+), ([\d.]+)\)", text)
    width = re.search(r"style\.set_border_width_all\((\d+)\)", text)
    radius = re.search(r"style\.set_corner_radius_all\((\d+)\)", text)
    margin = re.search(r"style\.content_margin_left = ([\d.]+)", text)
    top = re.search(r"style\.content_margin_top = ([\d.]+)", text)
    minw = re.search(r"panel\.custom_minimum_size = Vector2\((\d+), 0\)", text)
    sep = re.search(r"vbox\.add_theme_constant_override\(\"separation\", (\d+)\)", text)
    bodyw = re.search(r"body_label\.custom_minimum_size = Vector2\((\d+), 0\)", text)
    btnh = re.search(r"button\.custom_minimum_size = Vector2\(0, (\d+)\)", text)
    return {
        "bg": tuple(float(bg.group(i)) for i in (1, 2, 3, 4)),
        "border": tuple(float(border.group(i)) for i in (1, 2, 3, 4)),
        "bw": int(width.group(1)),
        "radius": int(radius.group(1)),
        "margin": float(margin.group(1)),
        "mtop": float(top.group(1)),
        "minw": int(minw.group(1)) if minw else 500,
        "sep": int(sep.group(1)) if sep else 10,
        "bodyw": float(bodyw.group(1)) if bodyw else 452.0,
        "btnh": int(btnh.group(1)) if btnh else 48,
    }


def start_copy() -> tuple[str, str, str]:
    """The start panel's title, body and button text, from hud.gd."""
    text = HUD.read_text()
    m = re.search(r'_make_panel\(\s*"([^"]+)",\s*((?:\s*(?:"[^"]*"|\+)\s*)+),\s*"([^"]+)"', text, re.S)
    if not m:
        raise SystemExit("preview_ui: cannot find the start panel copy in hud.gd")
    title = m.group(1)
    body_raw = m.group(2)
    body = "".join(re.findall(r'"([^"]*)"', body_raw)).replace("\\n", "\n")
    return title, body, m.group(3)


def wrap(draw: ImageDraw.ImageDraw, text: str, font, width: float) -> list[str]:
    lines: list[str] = []
    for para in text.split("\n"):
        if not para.strip():
            lines.append("")
            continue
        cur = ""
        for word in para.split():
            trial = f"{cur} {word}".strip()
            if draw.textlength(trial, font=font) <= width:
                cur = trial
            else:
                lines.append(cur)
                cur = word
        lines.append(cur)
    return lines


def draw_start(over: Image.Image) -> dict:
    """Draw the start panel centred, as CenterContainer would place it."""
    st = panel_style()
    title, body, button = start_copy()
    win_w, win_h = over.size
    d = ImageDraw.Draw(over, "RGBA")

    f_title = ImageFont.truetype(str(FONT_DIR / "DejaVuSans-Bold.ttf"), TITLE_PT)
    f_body = ImageFont.truetype(str(FONT_DIR / "DejaVuSans.ttf"), BODY_PT)
    f_btn = ImageFont.truetype(str(FONT_DIR / "DejaVuSans.ttf"), BUTTON_PT)

    inner = st["bodyw"]
    lines = wrap(d, body, f_body, inner)
    line_h = BODY_PT + 7
    title_h = TITLE_PT + 8

    box_w = st["minw"]
    content_h = (st["mtop"] * 2 + title_h + st["sep"]
                 + len(lines) * line_h + st["sep"] + st["btnh"])
    box_h = content_h
    x = (win_w - box_w) / 2
    y = (win_h - box_h) / 2

    # The stylebox.
    d.rounded_rectangle(
        [x, y, x + box_w, y + box_h], radius=st["radius"],
        fill=tuple(int(c * 255) for c in st["bg"]),
        outline=tuple(int(c * 255) for c in st["border"]),
        width=st["bw"])

    cx = x + box_w / 2
    cy = y + st["mtop"]
    tw = d.textlength(title, font=f_title)
    d.text((cx - tw / 2, cy), title, font=f_title, fill=(255, 224, 140, 255))
    cy += title_h + st["sep"]

    for ln in lines:
        if ln:
            lw = d.textlength(ln, font=f_body)
            d.text((cx - lw / 2, cy), ln, font=f_body, fill=(230, 235, 255, 255))
        cy += line_h
    cy += st["sep"]

    # The button: Godot's default theme is a light grey rounded box.
    bx0, bx1 = x + st["margin"], x + box_w - st["margin"]
    d.rounded_rectangle([bx0, cy, bx1, cy + st["btnh"]], radius=5,
                        fill=(94, 100, 118, 255), outline=(150, 158, 178, 255), width=1)
    bw = d.textlength(button, font=f_btn)
    d.text((cx - bw / 2, cy + (st["btnh"] - BUTTON_PT) / 2 - 2), button,
           font=f_btn, fill=(240, 242, 250, 255))

    return {"box": (x, y, box_w, box_h), "lines": len(lines),
            "button_bottom": cy + st["btnh"], "window_h": win_h}


def draw_end_panels(over: Image.Image) -> list[Path]:
    """The win and death panels, with the stats copy main.gd feeds them."""
    st = panel_style()
    win_w, win_h = over.size
    out = []
    panels = [
        ("The gate opens",
         "Every room held, and the Lord is down.\n"
         "\"I run to the rock, and the rock was a-crying.\"\n\n"
         "Time:  4:12\nSouls carried:  23\n"
         "Runs played:  3\n\nBest:  4:12 / 23 souls\n\n"
         "You leave this floor sharper than you found it.",
         "\u21bb   New Run  (R)", "ui_win.png"),
        ("Caught by the hounds",
         "Reached room 3 of 4.\n\nTime:  2:47\nSouls carried:  11",
         "\u21bb   Try Again  (R)", "ui_dead.png"),
        # The pause card. Its copy is the LITERAL body string in hud.gd's
        # _make_panel call, so this render cannot drift from the game: if the
        # text changes there and not here, the picture is wrong and obviously so.
        ("Paused",
         "Esc  resume\nR  abandon this run and start a new floor\n\n"
         "The clock is stopped, and so are the hounds.",
         "\u25b6   Resume  (Esc)", "ui_paused.png"),
    ]
    f_title = ImageFont.truetype(str(FONT_DIR / "DejaVuSans-Bold.ttf"), TITLE_PT)
    f_body = ImageFont.truetype(str(FONT_DIR / "DejaVuSans.ttf"), BODY_PT)
    f_btn = ImageFont.truetype(str(FONT_DIR / "DejaVuSans.ttf"), BUTTON_PT)
    line_h = BODY_PT + 7
    title_h = TITLE_PT + 8
    for title, body, button, name in panels:
        img = over.copy()
        d = ImageDraw.Draw(img, "RGBA")
        lines = wrap(d, body, f_body, st["bodyw"])
        box_w = st["minw"]
        box_h = (st["mtop"] * 2 + title_h + st["sep"]
                 + len(lines) * line_h + st["sep"] + st["btnh"])
        x = (win_w - box_w) / 2
        y = (win_h - box_h) / 2
        d.rounded_rectangle([x, y, x + box_w, y + box_h], radius=st["radius"],
                            fill=tuple(int(c * 255) for c in st["bg"]),
                            outline=tuple(int(c * 255) for c in st["border"]),
                            width=st["bw"])
        cx = x + box_w / 2
        cy = y + st["mtop"]
        tw = d.textlength(title, font=f_title)
        d.text((cx - tw / 2, cy), title, font=f_title, fill=(255, 224, 140, 255))
        cy += title_h + st["sep"]
        for ln in lines:
            if ln:
                lw = d.textlength(ln, font=f_body)
                d.text((cx - lw / 2, cy), ln, font=f_body, fill=(230, 235, 255, 255))
            cy += line_h
        cy += st["sep"]
        bx0, bx1 = x + st["margin"], x + box_w - st["margin"]
        d.rounded_rectangle([bx0, cy, bx1, cy + st["btnh"]], radius=5,
                            fill=(94, 100, 118, 255), outline=(150, 158, 178, 255), width=1)
        bw = d.textlength(button, font=f_btn)
        d.text((cx - bw / 2, cy + (st["btnh"] - BUTTON_PT) / 2 - 2), button,
               font=f_btn, fill=(240, 242, 250, 255))
        path = OUT / name
        img.convert("RGB").save(path)
        out.append(path)
        print(f"  {name}: panel {box_w:.0f}x{box_h:.0f}, {len(lines)} lines, "
              f"bottom {y + box_h:.0f} of {win_h}")
    return out


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    world = OUT / "start.png"
    if not world.exists():
        raise SystemExit("preview_ui: run tools/preview_render.py first")
    # Draw the start panel on a COPY. It used to be drawn into `over`, which was
    # then handed to draw_end_panels as the background for the win and death
    # panels - so both of those renders showed the start panel peeking out from
    # behind the end panel. That is a preview artefact, not a game bug (main.gd
    # hides the start panel before it shows an end one), but a screenshot that
    # shows something the game cannot do is worse than no screenshot.
    world_img = Image.open(world).convert("RGBA")
    over = world_img.copy()
    info = draw_start(over)
    path = OUT / "ui_start.png"
    over.convert("RGB").save(path)
    x, y, w, h = info["box"]
    print(f"start panel {w:.0f}x{h:.0f} at ({x:.0f}, {y:.0f}), "
          f"{info['lines']} body lines, button bottom {info['button_bottom']:.0f}"
          f" of {info['window_h']}")
    print(f"  -> {path.relative_to(ROOT)}")
    draw_end_panels(world_img)
    return 0


if __name__ == "__main__":
    sys.exit(main())
