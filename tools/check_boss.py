#!/usr/bin/env python3
"""Check that the Lord is a fight, not a wall.

Three of these four shipped as runtime errors in the editor's own log, and the
fourth shipped as "the boss is too hard". None of them was visible to any gate,
because a gate that only reads whether a symbol EXISTS cannot see:

  * a node parented twice - `_make_label()` already adds the child, so the
    extra `add_child()` threw and aborted the rest of the builder, which is why
    the boss bar never appeared even though its code was all there;
  * `global_position` set on a node not yet in the tree - the engine logs
    `!is_inside_tree()` and hands back Transform3D(), so the assignment is a
    silent no-op and he spawns at the scene origin, on top of the player;
  * an `@onready` variable declared for a node nothing reads;
  * and REACH: the player's sword is 1.9 m and the hound's bite lands at
    catch_distance * 1.6, so a boss with catch_distance 1.9 could bite from
    3.0 m - further than the player can swing. He was unwinnable without
    trades, and no amount of health tuning fixes a fight you cannot stand in.

    python3 tools/check_boss.py

Exit code 1 on any violation.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LORD = ROOT / "scripts" / "lord.gd"
MAIN = ROOT / "scripts" / "main.gd"
HUD = ROOT / "scripts" / "hud.gd"
PLAYER = ROOT / "scripts" / "player.gd"


def code(text: str) -> str:
    return "\n".join(line.split("#", 1)[0] for line in text.split("\n"))


def number(text: str, name: str, default: float | None = None) -> float:
    """A number however the file states it: a declaration, a const, or - for
    values the boss sets in _ready() so one source of truth owns them - a plain
    assignment of a literal."""
    m = re.search(rf"^(?:@export )?var {name}: float = ([-\d.]+)", text, re.M)
    if m is None:
        m = re.search(rf"^const {name}: float = ([-\d.]+)", text, re.M)
    if m is None:
        m = re.search(rf"^\t{name} = ([-\d.]+)$", text, re.M)
    if m is None:
        if default is not None:
            return default
        raise SystemExit(f"check_boss: cannot find {name}")
    return float(m.group(1))


def main() -> int:
    problems: list[str] = []
    lord = code(LORD.read_text())
    main_src = code(MAIN.read_text())
    hud = code(HUD.read_text())
    player = code(PLAYER.read_text())

    # --- 1. the boss bar must be buildable -------------------------------
    build = hud[hud.index("func _build_boss_bar"):] if "_build_boss_bar" in hud else ""
    # _make_label() parents its label. Re-adding it throws - unless the builder
    # first takes it back out of the tree, which is the explicit form this gate
    # demands, because "it is already parented somewhere" is not visible from
    # inside add_child().
    if "add_child(_boss_caption)" in build \
            and "remove_child(_boss_caption)" not in build:
        problems.append(
            "hud.gd _build_boss_bar() adds _boss_caption with add_child() but "
            "_make_label() already parents it: that throws "
            '"already has a parent" and aborts the rest of the builder, so '
            "the bar never appears")
    for name in ("_boss_bar", "_boss_caption"):
        if f"add_child({name})" not in build:
            problems.append(f"hud.gd never adds {name} to the tree")

    # --- 2. nothing placed before it is in the tree ----------------------
    if "global_position" in main_src:
        summon = main_src[main_src.index("func _summon_lord"):]
        add_at = summon.find("enemies_node.add_child(lord)")
        glob_at = summon.find("lord.global_position")
        if glob_at != -1 and add_at != -1 and glob_at < add_at:
            problems.append(
                "main.gd sets lord.global_position BEFORE add_child(), which is "
                "a silent no-op (!is_inside_tree()) - he spawns at the origin, "
                "against the player. Set `position` before, or `global_position` "
                "after")

    # --- 3. no @onready variable that nothing reads ----------------------
    onready = re.findall(r"^@onready var (\w+):", lord, re.M)
    for name in onready:
        uses = len(re.findall(rf"\b{name}\b", lord))
        if uses <= 1:
            problems.append(
                f"lord.gd declares @onready var {name} and never reads it - the "
                f"editor warns UNUSED_PRIVATE_CLASS_VARIABLE")

    # --- 4. reach: he must not outrange the player's sword ---------------
    reach = number(player, "attack_reach")
    catch = number(lord, "catch_distance")
    lunge = number(lord, "lunge_range", 0.0)
    # Enemy._update_bite lands a bite inside catch_distance * 1.6.
    threat = catch * 1.6
    if threat > reach:
        problems.append(
            f"the Lord's bite lands at {threat:.2f} m (catch_distance "
            f"{catch:.2f} * 1.6) but the player's sword only reaches "
            f"{reach:.2f} m. He outranges the player, so there is no distance "
            f"at which the player can deal damage without being traded with - "
            f"the fight is arithmetically unwinnable, not hard")
    if lunge > reach * 1.45:
        problems.append(
            f"the Lord starts a bite at {lunge:.2f} m, well outside the "
            f"player's {reach:.2f} m reach: the player commits to a swing and "
            f"eats a lunge before it lands")
    if lunge < threat:
        problems.append(
            f"lunge_range {lunge:.2f} is INSIDE the bite's own reach "
            f"{threat:.2f}: he can never start a bite he is not already in range "
            f"for, so the telegraph never plays")

    # --- 5. he must not be a punching bag either ------------------------
    stun = re.search(r"const STUN_PER_HIT: float = ([\d.]+)", lord)
    swing_cd = number(player, "attack_cooldown")
    if stun is None:
        problems.append("lord.gd has no STUN_PER_HIT: he inherits a hound's "
                        "0.55 s stun, longer than the player's 0.45 s swing "
                        "cadence, so a stunned boss never gets a turn")
    elif float(stun.group(1)) >= swing_cd:
        problems.append(
            f"STUN_PER_HIT {stun.group(1)}s >= the player's swing cadence "
            f"{swing_cd}s: he is stunned for longer than the gap between "
            f"swings, so mashing removes him from the fight entirely")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1
    print(f"check_boss: reach {reach:.2f} m vs his {threat:.2f} m threat, "
          f"bite from {lunge:.2f} m, {stun.group(1) if stun else '?'}s stun - "
          f"he can be stood in front of and punished")
    return 0


if __name__ == "__main__":
    sys.exit(main())
