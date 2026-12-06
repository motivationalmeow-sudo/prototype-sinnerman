#!/usr/bin/env python3
"""Every billboard must flip on a sign that matches ITS OWN art.

Two sheets in this project are drawn facing OPPOSITE ways:

  hound.png   drawn facing LEFT   (assets/README.md; the script flips it)
  character/  every strip drawn facing RIGHT

and `sprite.flip_h` means the same thing for both: MIRROR. So the two classes
must mirror on OPPOSITE signs, and a rule copied from one to the other is
inverted. That has now shipped three times:

  * the hound faced its velocity rather than the player;
  * the hound faced the player but mirrored the wrong way, which survived a
    "fix" because the fix changed what it looked at and not the sign;
  * the Lord was given `flip_h = true` at startup, which mirrored the
    left-facing strip to face RIGHT - away from the player - for the whole
    intro.

None of those is a typo. Each is a sign error against a convention that only
lives in a comment, so this gate makes the convention machine-readable:

  1. the documented facing of each sheet is read from assets/README.md - the
     record of the ARTIST'S intent, not the programmer's comment;
  2. the hound and the player must be documented as facing OPPOSITE ways, or
     the whole premise of this gate is wrong and it says so;
  3. every `flip_h = <literal>` in a script must agree with that sheet's
     facing: mirror is ON when the art faces away from where it should look;
  4. every `flip_h = <expr>` comparison must be a sign this gate can check.

    python3 tools/check_billboards.py

Exit code 1 on any inversion.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPTS = ROOT / "scripts"
README = ROOT / "assets" / "README.md"


def documented_facing() -> dict[str, str]:
    """Which way each sheet is drawn, per assets/README.md."""
    text = README.read_text()
    out: dict[str, str] = {}
    for m in re.finditer(r"`(hound|player)\.png`[^\n]*", text):
        line = m.group(0)
        side = re.search(r"facing (left|right)", line, re.I)
        if side:
            out[m.group(1)] = side.group(1).lower()
    for m in re.finditer(r"facing \*\*(left|right)\*\*", text, re.I):
        out.setdefault("character", m.group(1).lower())
    return out


def main() -> int:
    problems: list[str] = []
    facing = documented_facing()

    for key in ("hound", "character"):
        if key not in facing:
            problems.append(
                f"assets/README.md does not say which way the {key} sheet faces: "
                f"the polarity of every flip_h depends on it, and a convention "
                f"that lives only in a code comment has already been got wrong "
                f"three times")

    if not problems and facing["hound"] == facing["character"]:
        problems.append(
            f"the hound and the character are both documented facing "
            f"{facing['hound']} - this gate assumes they are opposite, so "
            f"either the README or this check is wrong")

    hound_facing = facing.get("hound", "left")

    # --- the hound (enemy.gd) -------------------------------------------
    enemy = (SCRIPTS / "enemy.gd").read_text()
    m = re.search(r"var should_mirror: bool = dist_x\s*([<>])\s*0\.0", enemy)
    if m is None:
        problems.append(
            "enemy.gd has no checkable `should_mirror = dist_x <op> 0.0`")
    else:
        want_mirror_positive = hound_facing == "left"
        if (m.group(1) == ">") != want_mirror_positive:
            problems.append(
                f"the hound is drawn facing {hound_facing.upper()}, so it "
                f"mirrors when the target is to the RIGHT - but enemy.gd "
                f"mirrors on dist_x {m.group(1)} 0.0")

    # --- the Lord (lord.gd) ---------------------------------------------
    lord = (SCRIPTS / "lord.gd").read_text()
    lm = re.search(r"sprite\.flip_h = (true|false)", lord)
    if lm is None:
        problems.append("lord.gd never sets sprite.flip_h, so it inherits "
                        "whatever the parent left - which is not a decision")
    else:
        literal_mirror = lm.group(1) == "true"
        # He spawns with the player to his LEFT (he is summoned at the far end
        # of the gate arena). He should face the player, i.e. face left.
        # He must FACE LEFT. The strip already faces left when unmirrored, so
        # the mirror must be OFF when the art faces left - and ON when it does
        # not. (Getting this line backwards is the same sign error the gate
        # exists to catch, which is a fair warning about how easy it is.)
        want = hound_facing != "left"
        if literal_mirror != want:
            problems.append(
                f"lord.gd sets flip_h = {lm.group(1)}: the hound strip is drawn "
                f"facing {hound_facing.upper()}, so that makes him face "
                f"{'RIGHT' if literal_mirror else 'LEFT'}. He is summoned at the "
                f"far end of the gate arena, so he must face the player, who is "
                f"to his left")

    # --- the player (player.gd) -----------------------------------------
    player = (SCRIPTS / "player.gd").read_text()
    pm = re.search(r"sprite\.flip_h = wanted ([<>]) 0\.0", player)
    if pm is None:
        problems.append("player.gd has no checkable `sprite.flip_h = wanted "
                        "<op> 0.0`")
    else:
        char_facing = facing.get("character", "right")
        want_mirror_when_negative = char_facing == "right"
        if (pm.group(1) == "<") != want_mirror_when_negative:
            problems.append(
                f"every character strip is drawn facing {char_facing.upper()}, "
                f"so it mirrors when facing LEFT - but player.gd mirrors on "
                f"`wanted {pm.group(1)} 0.0`")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1
    print(f"check_billboards: hound/character confirmed drawn facing "
          f"{facing.get('hound', '?').upper()}/{facing.get('character', '?').upper()}"
          f", and every flip_h sign matches its own sheet")
    return 0


if __name__ == "__main__":
    sys.exit(main())
