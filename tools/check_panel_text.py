#!/usr/bin/env python3
"""Check that no panel title or label is wider than the box it is drawn in.

tools/check_ui_fit.py measures how TALL a panel is, because the bug it was
written for pushed the Start button off the bottom of the screen. It has never
measured how WIDE anything is, and that is a separate way to lose a screen.

The death panel's title read "The hounds caught you..." at 36 px: 520 px of
text inside a 452 px content column, so it spilled 34 px past the border on
each side and the ellipsis was clipped by the edge of the box. It had been on
screen since the panel was written.

The reason it survived is that a centred Label does not wrap, does not shrink
and does not complain. It simply draws through the border.

    python3 tools/check_panel_text.py

Exit code 1 if any measured string is too wide for its column.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HUD = ROOT / "scripts" / "hud.gd"

FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
## The panel width minus its content margins, as hud.gd sets both.
PANEL_W = 500
MARGIN = 24
TITLE_PT = 36


def strings(src: str, pattern: str) -> list[str]:
    """Literal strings passed as a particular argument position."""
    out = []
    for m in re.finditer(pattern, src, re.S):
        # Collapse `"a" + "b"` concatenations, then unescape.
        raw = "".join(re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1)))
        out.append(raw.replace("\\n", "\n").replace('\\"', '"'))
    return out


def measured(text: str, size: int) -> float:
    """Widest line of `text` at `size`, with a real font."""
    try:
        from PIL import Image, ImageDraw, ImageFont
    except ImportError:
        raise SystemExit(
            "check_panel_text: needs pillow (pip install pillow). It measures "
            "with a real font rather than guessing, which is the point.") from None
    draw = ImageDraw.Draw(Image.new("RGB", (8, 8)))
    font = ImageFont.truetype(FONT, size)
    return max((draw.textlength(line, font=font) for line in text.split("\n")),
               default=0.0)


def main() -> int:
    if not HUD.exists():
        print("  FAIL scripts/hud.gd is missing")
        return 1
    src = HUD.read_text()
    problems: list[str] = []
    column = PANEL_W - MARGIN * 2

    # Every _make_panel(title, body, button, ...) in the file.
    for m in re.finditer(r"_make_panel\((.*?)\)\n", src, re.S):
        args = m.group(1)
        # Every string literal in the argument list, in order: the title is
        # first, the button text is last, and everything between is the body.
        literals = [t.replace("\\n", "\n").replace('\\"', '"')
                    for t in re.findall(r'"((?:[^"\\]|\\.)*)"', args)]
        if len(literals) < 2:
            continue
        title, button = literals[0], literals[-1]
        body = "".join(literals[1:-1])
        for label, text, size in (("title", title, TITLE_PT),
                                  ("button", button, 22)):
            if not text:
                continue
            w = measured(text, size)
            if w > column:
                problems.append(
                    f"hud.gd: the {label} \"{text}\" is {w:.0f}px wide in a "
                    f"{column:.0f}px column, so it draws {w - column:.0f}px past "
                    f"the panel's border on each side. A centred Label does not "
                    f"wrap or shrink - it just overflows")
        # The body wraps, so only an unbreakable single word can overflow it,
        # and a word longer than the column is worth reporting too.
        for word in body.split():
            w = measured(word, 18)
            if w > column:
                problems.append(
                    f"hud.gd: the word \"{word}\" is {w:.0f}px wide and cannot "
                    f"wrap inside a {column:.0f}px column")

    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print(f"check_panel_text: every panel title and button fits its "
          f"{column:.0f}px column")
    return 0


if __name__ == "__main__":
    sys.exit(main())
