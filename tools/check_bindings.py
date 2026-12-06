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
  4. No verb inherits another verb's timing. `_pending_window` is the "stretch
     this one-shot clip to N seconds" request that `_retime()` sets for the
     leap, the brace and the dash, and it is consumed by whichever reaction
     plays next. The attack never set one, so it silently inherited the last
     verb's: leap (0.55 s) then swing inside that window and the 0.46 s swing
     played at 0.55 s; brace first and it played at 0.6 s. Every verb that
     plays a reaction must therefore say what its own window is.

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


def verb_keys_table(player_text: str) -> dict[str, str]:
    """player.gd's VERB_KEYS: action -> KEY_ name."""
    code = strip_comments(player_text)
    block = re.search(r"const VERB_KEYS: Dictionary = \{([^}]*)\}", code, re.S)
    if block is None:
        return {}
    return {m.group(1): m.group(2) for m in
            re.finditer(r'"(\w+)"\s*:\s*(KEY_[A-Z_0-9]+)', block.group(1))}


def registered_bindings(main_text: str,
                        verb_keys: dict[str, str]) -> dict[str, list[str]]:
    """action -> [key names] as main.gd registers them.

    Covers both literal `_add_key_action("x", [KEY_A])` calls and the loop that
    registers every entry of player.gd's VERB_KEYS, so the table is the single
    definition rather than a copy.
    """
    code = strip_comments(main_text)
    out: dict[str, list[str]] = {}
    for m in re.finditer(r'_add_key_action\(\s*"([a-z_]+)"\s*,\s*\[([^\]]*)\]',
                         code):
        keys = [k.strip() for k in m.group(2).split(",") if k.strip()]
        out[m.group(1)] = keys
    # The loop variable may be typed (`for action: String in ...`).
    if re.search(r"for\s+\w+\s*(?::\s*\w+\s*)?in\s+Player\.VERB_KEYS", code):
        for action, key in verb_keys.items():
            out[action] = [key]
    return out


def check_no_inherited_window(player_src: str) -> list[str]:
    """Each verb that plays a reaction must set or clear _pending_window."""
    problems: list[str] = []
    code = strip_comments(player_src)
    verbs = ("try_attack", "try_leap", "try_dash", "try_brace")
    for name in verbs:
        m = re.search(rf"func {name}\(\)[\s\S]*?\n\n\n", code)
        if m is None:
            continue
        body = m.group(0)
        plays = "_play_reaction(" in body
        if not plays:
            continue
        owns = "_retime(" in body or "_pending_window = 0.0" in body
        if not owns:
            problems.append(
                f"player.gd: {name}() plays a reaction but does not declare a "
                f"window - it will inherit _pending_window from whichever verb "
                f"ran before it and play at that verb's speed")
    return problems


def main() -> int:
    main_text = MAIN.read_text()
    player_text = PLAYER.read_text()
    player_code = strip_comments(player_text)

    problems: list[str] = []
    verbs = verb_keys_table(player_text)
    bindings = registered_bindings(main_text, verbs)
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

    # --- 3. the fallback table must agree with the action map -------------
    # player.gd VERB_KEYS is the one table both the action map and the physical
    # fallback read. Before that existed, `dash` was Shift in the map and Space
    # in the fallback, so space jumped and dashed.
    if not verbs:
        problems.append("player.gd: expected a VERB_KEYS table shared with the "
                        "InputMap, so the two cannot drift apart")
    else:
        for action, key in verbs.items():
            actual = bindings.get(action)
            if actual is None:
                problems.append(f"player.gd: VERB_KEYS has '{action}' but main.gd "
                                f"never registers that action")
            elif key not in actual:
                problems.append(
                    f"player.gd: VERB_KEYS binds '{action}' to {key}, but main.gd "
                    f"registers {' or '.join(actual)} - the fallback and the "
                    f"action map disagree")

    # --- 4. an action nobody reads is a binding waiting to rot ------------
    for action in sorted(bindings):
        if action.startswith("move_"):
            continue
        if not re.search(rf'"{action}"', player_code) and \
                not re.search(rf'"{action}"', main_text.replace(
                    f'_add_key_action("{action}"', "")):
            problems.append(f"'{action}' is registered in main.gd but never read "
                            f"- one of the two binding paths is dead")

    # --- 5. the keyboard has exactly one owner ----------------------------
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

    problems.extend(check_no_inherited_window(player_text))

    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    # --- 6. horizontal input must not be normalised -----------------------
    # This is a side-scroller: Y is gravity's. Reading a 2-D direction and
    # normalising it made diagonal input SLOWER (normalize(1,-1).x = 0.707), so
    # he lost 29% of his speed whenever he jumped while running.
    # The reader moved to KeyBindings: it is input plumbing, not player state,
    # and player.gd is at its size limit. The gate follows the CODE, not the
    # file it used to live in.
    direction = re.search(r"static func horizontal[\s\S]*?\n\n\n",
                          (ROOT / "scripts" / "key_bindings.gd").read_text())
    if direction is None:
        problems.append("key_bindings.gd: cannot find horizontal()")
    else:
        body = direction.group(0)
        if "normalized()" in body:
            problems.append(
                "key_bindings.gd: horizontal() normalises its result; on a "
                "single axis that scales speed by 0.707 and makes jumping while "
                "running slower than running")
        if re.search(r"dir\.y", body):
            problems.append(
                "key_bindings.gd: horizontal() sets dir.y, but this is a "
                "side-scroller and Y belongs to gravity - the value is ignored "
                "at the call site, and reading it is what made normalising look "
                "necessary")

    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_bindings: one action per key, one owner for the keyboard, "
          "fallbacks agree with the map")
    return 0


if __name__ == "__main__":
    sys.exit(main())
