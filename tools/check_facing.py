#!/usr/bin/env python3
"""The billboard must face the way he walks.

Every character strip is drawn facing right, so facing left is the mirrored
draw. That makes `sprite.flip_h` a single piece of state with two jobs: it has
to agree with movement, and it has to survive the verbs that also want a say
(leap, dash, smite, flinch).

The failure this catches is the one that shipped: the player never flipped at
all while walking, because only the verbs wrote flip_h and locomotion did not.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLAYER = ROOT / "scripts" / "player.gd"


def strip_comments(source: str) -> str:
    return re.sub(r"(?m)(?<!\\)#.*$", "", source)


def check(player_src: str) -> list[str]:
    code = strip_comments(player_src)
    problems: list[str] = []

    # --- 1. one writer ----------------------------------------------------
    writers = []
    writers_positions = []
    positions: list[int] = []
    for m in re.finditer(r"^\s*([\w\.]+)\.flip_h\s*=(?!=)", code, re.M):
        line_start = code.rfind("\n", 0, m.start()) + 1
        line = code[line_start:code.find("\n", m.start())]
        writers.append((m.group(1), line.strip()))
        positions.append(m.start())
    writers_positions.append(positions)
    # Assignments are allowed only inside _set_facing. Presence inside the
    # helper is not enough - a stray write elsewhere must be caught by POSITION.
    body = re.search(r"func _set_facing\([\s\S]*?\nfunc ", code)
    if not body:
        problems.append("player.gd: no _set_facing() helper - flip_h has no "
                        "single owner")
        return problems
    helper = body.group(0)
    helper_start = body.start()
    helper_end = helper_start + len(helper)
    for m, (target, line) in zip(writers_positions[0], writers):
        if target != "sprite" or not (helper_start <= m < helper_end):
            problems.append(f"player.gd: {line!r} writes {target}.flip_h "
                            f"outside _set_facing() - one owner only")
    if not writers:
        problems.append("player.gd: nothing writes flip_h at all")
    if "sprite.flip_h" not in helper:
        problems.append("player.gd: _set_facing() does not set sprite.flip_h")

    # --- 2. movement calls it --------------------------------------------
    # Find the input-driven branch of the physics step and require a facing
    # call on the horizontal input, not on velocity (a knockback would spin him).
    # The input reader moved to KeyBindings; the gate looks for the CALL, so it
    # keeps working wherever the reader lives.
    # Bounded by the next function definition rather than by a character
    # count: a comment or an acceleration ramp added between the input and the
    # facing call must not look like the call has gone missing.
    walk = re.search(r"var input_dir: Vector2 = [\w.]+\([^)]*\)"
                     r"((?:(?!\nfunc )[\s\S]){0,1200}?)_set_facing\(([^)]*)\)",
                     code)
    if walk is None:
        problems.append("player.gd: walking never sets the facing - he must "
                        "turn round when he walks the other way")
    else:
        arg = walk.group(2).strip()
        if "input_dir.x" not in arg:
            problems.append(f"player.gd: facing is driven by {arg!r}; it must "
                            f"come from the input, or a knockback spins him")

    # --- 3. the default is right ------------------------------------------
    # A left-facing default would mirror the idle pose for no reason.
    if not re.search(r"var _facing: float = 1\.0", code):
        problems.append("player.gd: expected _facing to default to 1.0 "
                        "(the art is drawn facing right)")

    return problems


def check_body_offset_tracks_flip(player_src: str) -> list[str]:
    """The body offset must be re-applied when `flip_h` changes.

    `flip_h` mirrors the cell about the SPRITE's origin, not about the
    character's feet. A clip with a non-zero `body_offset` is therefore placed
    correctly for one facing and off by twice the offset for the other - the
    flinch would slide him 0.86 m every time he was hit from the far side.

    Two things are required, and either alone is a bug:
      * the horizontal placement mirrors the offset with the draw;
      * the function that owns `flip_h` re-places the sprite after flipping.
    """
    code = strip_comments(player_src)
    problems: list[str] = []
    if "sprite_offset_x" not in code:
        problems.append("player.gd: the body offset is never applied - clips "
                        "with a weapon in the crop will draw off their feet")
        return problems
    # Mirror with the draw: the placement must look at flip_h.
    place = re.search(
        r"func _apply_clip_offset_x.*?(?=\nfunc |\Z)", code, re.S)
    if place is None:
        problems.append("player.gd: no single function places the billboard "
                        "horizontally")
    elif "flip_h" not in place.group(0):
        problems.append("player.gd: _apply_clip_offset_x() ignores flip_h, so "
                        "the offset is applied the wrong way round when he "
                        "faces the other way")
    helper = re.search(r"func _set_facing.*?(?=\nfunc |\Z)", code, re.S)
    if helper is None:
        problems.append("player.gd: no _set_facing() helper")
    elif "_apply_clip_offset_x" not in helper.group(0):
        problems.append("player.gd: _set_facing() flips the sprite but does "
                        "not re-place it, so he steps sideways on every turn")
    return problems


def main() -> int:
    if not PLAYER.exists():
        print(f"check_facing: missing {PLAYER.relative_to(ROOT)}")
        return 1
    source = PLAYER.read_text()
    problems = check(source) + check_body_offset_tracks_flip(source)
    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_facing: the billboard faces the way he walks, and one "
          "function owns it")
    return 0


if __name__ == "__main__":
    sys.exit(main())
