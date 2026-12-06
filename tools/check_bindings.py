#!/usr/bin/env python3
"""Check that no key triggers two verbs, and that bindings live in one place.

A key doing two things is invisible to every other gate. It shipped once:
`dash` was registered on Shift, but `_unhandled_input` ALSO mapped a physical
KEY_SPACE to `try_dash()`. So pressing space jumped *and* dashed - and because
the dash returns early while airborne, the dash simply re-armed its cooldown on
every jump.

The cause is two binding paths for the same input:

  * the InputMap actions built in main.gd `_setup_input_map()` and read in
    player.gd `_process`, and
  * a hand-rolled physical-key check that bypassed the map.

This gate enforces:

  1. Every action registered in main.gd is claimed by exactly one key.
  2. The fallback key passed to `_just_pressed()` in player.gd matches the key
     actually registered for that action - a stale fallback is a second binding
     that only fires when the action map is empty.
  3. `_unhandled_input()` handles mouse buttons only, so the keyboard has
     exactly one owner.

    python3 tools/check_bindings.py

Exit code 1 on any conflict.
"""

from __future__ import annotations

import re
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAIN = ROOT / "scripts" / "main.gd"
PLAYER = ROOT / "scripts" / "player.gd"


def strip_comments(text: str) -> str:
    return "\n".join(line.split("#", 1)[0] for line in text.split("\n"))


def registered_bindings(main_text: str) -> dict[str, list[str]]:
    """action -> [key names] from `_add_key_action("x", [KEY_A, KEY_B])`."""
    out: dict[str, list[str]] = {}
    for m in re.finditer(r'_add_key_action\(\s*"([a-z_]+)"\s*,\s*\[([^\]]*)\]',
                         strip_comments(main_text)):
        keys = [k.strip() for k in m.group(2).split(",") if k.strip()]
        out[m.group(1)] = keys
    return out


def main() -> int:
    main_text = MAIN.read_text()
    player_text = PLAYER.read_text()
    player_code = strip_comments(player_text)

    problems: list[str] = []
    bindings = registered_bindings(main_text)
    if not bindings:
        print("check_bindings: cannot find _add_key_action() calls in main.gd")
        return 1

    # --- 1. one key, one action -------------------------------------------
    owners: dict[str, list[str]] = defaultdict(list)
    for action, keys in bindings.items():
        for key in keys:
            owners[key].append(action)
    for key, actions in sorted(owners.items()):
        if len(actions) > 1:
            problems.append(f"{key} is bound to more than one action: "
                            f"{', '.join(sorted(actions))}")

    print(f"check_bindings: {len(bindings)} actions, {len(owners)} keys")
    for action in sorted(bindings):
        print(f"  {action:12s} {' or '.join(bindings[action])}")

    # --- 2. fallback keys must match the registered key --------------------
    for m in re.finditer(r'_just_pressed\(\s*"([a-z_]+)"\s*,\s*(KEY_[A-Z_0-9]+)\s*\)',
                         player_code):
        action, fallback = m.group(1), m.group(2)
        line_no = player_code[:m.start()].count("\n") + 1
        actual = bindings.get(action)
        if actual is None:
            continue
        if fallback not in actual:
            problems.append(
                f"player.gd:{line_no}: _just_pressed(\"{action}\", {fallback}) "
                f"but main.gd binds {action} to {' or '.join(actual)} - the "
                f"fallback is a second, conflicting binding")

    # --- 3. the keyboard has exactly one owner ----------------------------
    unhandled = re.search(r"func _unhandled_input[\s\S]*?\n\n\n", player_code)
    if unhandled is None:
        problems.append("player.gd: cannot find _unhandled_input()")
    else:
        body = unhandled.group(0)
        key_hits = re.findall(r"\bKEY_[A-Z_0-9]+", body)
        if key_hits:
            problems.append(
                "player.gd: _unhandled_input() binds physical keys "
                f"({', '.join(sorted(set(key_hits)))}) on top of the InputMap; "
                f"keyboard bindings must live only in main.gd _setup_input_map()")

    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_bindings: every key has exactly one action, and the keyboard "
          "has one owner")
    return 0


if __name__ == "__main__":
    sys.exit(main())
