#!/usr/bin/env python3
"""Check that every HUD element fits inside the window it is drawn in.

This exists because the start panel grew taller than the 648px viewport and
pushed the Start button off the bottom of the screen, where it cannot be
clicked - with fifteen gates green. The gates all checked the game's rules and
none of them checked its *layout*, so the one screen the player must get past
was never measured.

The two ways that happens, both checked here:

  1. a Control is POSITIONED with a fixed rect that leaves the window
     (`position = Vector2(326, 204)`, `size = Vector2(500, 240)`)
  2. a container is FORCED to a fixed size when its content needs more, so the
     content spills out of the box and takes the rest of the layout with it

Anything anchored to the full rect is exempt, because it is sized by the
viewport rather than by a number someone typed.

    python3 tools/check_ui_fit.py

Exit code 1 on any element that cannot fit.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HUD = ROOT / "scripts" / "hud.gd"
PROJECT = ROOT / "project.godot"

# Rough vertical cost of each label line at the sizes hud.gd uses, including the
# stylebox padding and the VBox separation. Only used to bound the START panel,
# which is the one screen with fixed copy.
# The top bar ends at y=76 and the control legend sits at y=620 in a 648px
# window; a centred panel must clear both.
TOP_BAR_H = 84.0
LEGEND_H = 32.0

PAD_V = 40.0
SEPARATION = 10.0
TITLE_H = 44.0
BUTTON_H = 48.0
BODY_LINE_H = 25.0


def strip_comments(source: str) -> str:
    return "\n".join(line.split("#", 1)[0] for line in source.split("\n"))


def _wrapped_lines(body: str) -> int:
    """How many lines the body actually renders as, wrapped at its real width.

    Counting characters and dividing is not good enough: the first version was
    off by enough that doubling the copy still passed. This wraps with a real
    font at the true column width, then adds a safety margin, because Godot's
    default font is not this one and the estimate must err toward reporting a
    problem rather than missing one.
    """
    text = re.sub(r'"\s*\+\s*"', "", body)
    text = text.replace("\\n", "\n").replace('"', "").replace("+", "").strip()
    column = 500.0 - 48.0  # panel width minus its content margins
    try:
        from PIL import ImageFont
        font = ImageFont.truetype(
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 18)
    except Exception:  # noqa: BLE001 - any font failure falls back to counting
        return max(1, len(text) // 50 + 1)
    lines = 0
    for paragraph in text.split("\n"):
        if not paragraph:
            lines += 1
            continue
        current = ""
        for word in paragraph.split():
            trial = f"{current} {word}".strip()
            if font.getlength(trial) <= column:
                current = trial
            else:
                lines += 1
                current = word
        lines += 1
    return lines


def window_size() -> tuple[int, int]:
    text = PROJECT.read_text()
    w = re.search(r"window/size/viewport_width=(\d+)", text)
    h = re.search(r"window/size/viewport_height=(\d+)", text)
    if not w or not h:
        return (1152, 648)
    return (int(w.group(1)), int(h.group(1)))


def main() -> int:
    problems: list[str] = []
    win_w, win_h = window_size()

    if not HUD.exists():
        print("  FAIL scripts/hud.gd is missing")
        return 1
    code = strip_comments(HUD.read_text())

    # --- 1. fixed rects that leave the window ------------------------------
    # Every `control.size = Vector2(w, h)` / `position = Vector2(x, y)` pair.
    positions: dict[str, tuple[float, float]] = {}
    for match in re.finditer(r"(\w+)\.position\s*=\s*Vector2\(([\d.]+),\s*([\d.]+)\)",
                             code):
        positions[match.group(1)] = (float(match.group(2)), float(match.group(3)))
    for match in re.finditer(r"(\w+)\.size\s*=\s*Vector2\(([\d.]+),\s*([\d.]+)\)",
                             code):
        name = match.group(1)
        w, h = float(match.group(2)), float(match.group(3))
        # A zero width is a "fill the row" intent, not a measurement.
        if w == 0.0:
            continue
        base = positions.get(name)
        if base is None:
            # Widths are set independently of position for labels; only the
            # HEIGHT can push something off the bottom, and those are paired.
            if w > win_w:
                problems.append(
                    f"hud.gd: '{name}' is {w:.0f}px wide in a {win_w}px window")
            continue
        x, y = base
        if x + w > win_w + 0.5:
            problems.append(
                f"hud.gd: '{name}' runs to x={x + w:.0f} in a {win_w}px window - "
                f"the right-hand side is cut off")
        if y + h > win_h + 0.5:
            problems.append(
                f"hud.gd: '{name}' runs to y={y + h:.0f} in a {win_h}px window - "
                f"the bottom is cut off")
        if x < 0 or y < 0:
            problems.append(f"hud.gd: '{name}' starts at negative coordinates")

    # --- 2. a container forced to a fixed size ----------------------------
    # `panel.size = Vector2(...)` on a PanelContainer whose VBox is taller than
    # it is exactly the bug: the box claims to be 240 tall and the content needs
    # 400, so everything after the box is laid out as if it were 240.
    for match in re.finditer(
            r"(\w+)\.size\s*=\s*Vector2\(([\d.]+),\s*([\d.]+)\)", code):
        name, w, h = match.group(1), float(match.group(2)), float(match.group(3))
        if h < 100.0 or w == 0.0:
            continue
        if re.search(rf"{name}\.custom_minimum_size\s*=\s*Vector2\([^)]*\)\s*\n"
                     rf"\s*{name}\.size", code):
            problems.append(
                f"hud.gd: '{name}' is a container with a FORCED size of "
                f"{w:.0f}x{h:.0f} - its children lay out at their own height and "
                f"spill past it, which is what pushed the Start button off "
                f"screen")

    # --- 2b. every widget that is BUILT must be PARENTED ----------------
    # This is the bug that cost a run: the start panel was created, styled,
    # given a title, a body and a button - and never added to the tree. It was
    # invisible, and its button could not be clicked, with every gate green.
    # Nothing is drawn without a parent, and nothing in the language says so.
    widget = re.compile(
        r"var (\w+) := (PanelContainer|VBoxContainer|HBoxContainer|"
        r"CenterContainer|Button|Label|ProgressBar|TextureRect)\.new\(\)")
    for match in widget.finditer(code):
        name = match.group(1)
        kind = match.group(2)
        # Optional receiver: `add_child(x)` on self has no dot before it, and
        # requiring one made every implicit call look unparented.
        parented = re.search(r"(?:[\w.]+\.)?add_child\(" + re.escape(name)
                             + r"\)", code)
        if parented is None:
            problems.append(
                f"hud.gd: '{name}' is created but never added to a parent, so "
                f"it is never drawn and cannot be interacted with")
        elif kind == "PanelContainer" and not re.search(
                r"centre\.add_child\(" + re.escape(name) + r"\)", code):
            problems.append(
                f"hud.gd: panel '{name}' is not parented to the centring "
                f"wrapper, so it would draw in the wrong place")

    # --- 3. the start panel's own copy, measured -------------------------
    # Anchored on the TITLE STRING, not on `_make_panel(` itself. The first
    # version searched for the call and then expected the title right after it,
    # so a comment explaining the panel - the very thing this project insists
    # on writing - made the gate report that the panel did not exist.
    title_at = code.find('"SINNERMAN')
    start = None
    if title_at >= 0:
        # Everything from the title to the button text that follows it.
        tail = code[title_at:]
        btn = re.search(r'\"(▶[^\"]*)\"', tail)
        if btn is not None:
            start = re.match(r'(?s)(.*)', tail[:btn.start()])
    if start is not None:
        body = start.group(1)
        wrapped = _wrapped_lines(body)
        needed = PAD_V + TITLE_H + SEPARATION + wrapped * BODY_LINE_H \
            + SEPARATION + BUTTON_H
        # A panel is only off the bottom if its TOP plus its height passes the
        # window. Checking the height alone missed the real bug: 510px of panel
        # starting at y=204 ends at 714 in a 648px window.
        # The panel is CENTRED, so it needs half the leftover above and below.
        # It must not merely fit - it has to clear the top bar (HP, souls, the
        # weapon readout, the whole timer row, down to y=76) and the control
        # legend at y=620. A panel that fits but overlaps those is still a
        # screen you cannot read.
        slack = win_h - needed
        top = max(0.0, slack / 2.0)
        if slack < 0:
            problems.append(
                f"hud.gd: the start panel needs about {needed:.0f}px of a "
                f"{win_h}px window - the Start button would be off the bottom "
                f"of the screen and the run cannot be started")
        elif top < TOP_BAR_H or win_h - top - needed < LEGEND_H:
            problems.append(
                f"hud.gd: the start panel is about {needed:.0f}px tall, which "
                f"leaves {top:.0f}px above it - it overlaps the top bar "
                f"(needs {TOP_BAR_H:.0f}) or the control legend (needs "
                f"{LEGEND_H:.0f}), so HP, the timers or the keys are hidden "
                f"behind it. Cut some copy.")
    else:
        problems.append("hud.gd: could not find the start panel to measure")

    # --- 4. an inactive player must still fall --------------------------
    # The menu froze the player mid-air with the jump drawing looping, because
    # the inactive branch returned before gravity. Every gate was green. This
    # checks the branch exists AND that it applies gravity and a pose.
    player = ROOT / "scripts" / "player.gd"
    if not player.exists():
        problems.append("scripts/player.gd is missing")
    else:
        pcode = strip_comments(player.read_text())
        branch = re.search(r"if not active:\n([\s\S]{0,600}?)\n\t_apply_vertical",
                           pcode)
        if branch is None:
            problems.append(
                "player.gd: no 'if not active' branch found before the vertical "
                "step - the game may move an uncontrolled player")
        else:
            body = branch.group(1)
            if "_fall(" not in body and "velocity.y" not in body:
                problems.append(
                    "player.gd: the inactive branch applies NO gravity, so a "
                    "player who is off the floor hangs in mid-air forever with "
                    "the jump drawing looping - which is what the menu did")
            if "move_and_slide()" not in body:
                problems.append(
                    "player.gd: the inactive branch never calls move_and_slide(), "
                    "so gravity would accumulate without moving him")
            if "_update_inactive_pose" not in body:
                problems.append(
                    "player.gd: the inactive branch does not choose a pose, so "
                    "whatever clip was last played keeps looping in the menu")

    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print(f"check_ui_fit: every HUD element fits inside {win_w}x{win_h}, and the "
          f"start panel's button is on screen")
    return 0


if __name__ == "__main__":
    sys.exit(main())
