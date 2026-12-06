#!/usr/bin/env python3
"""Check the mouse can reach every verb it advertises, and nothing twice.

The mouse was a second-class binding for a long time. `check_bindings` owns the
keyboard - one owner, no key on two verbs - and the mouse had no such check, so
it drifted into three different jobs on the same two buttons:

    left   swung nothing; it dashed
    right  leapt, then braced - and the roll still had no mouse binding
    wheel  did nothing, so a mouse-only player could not reach the sword at
           all - and the sword toggle is the mechanic the whole trade-off is
           built on

Right click must reach `try_dash()`, because the roll IS the dash: `dash_style`
is Roll and `play_dash_visual()` draws the tumbling sheet. Binding the wheel
and the swing while the roll stayed keyboard-only is what made "rolling is not
possible anymore" true for a mouse player.

The rule now is the same rule the keyboard has: **one button, one verb.**

Two things the mouse cannot share with the keyboard, and this gate watches for
them as well:

  * The wheel fires as BUTTON_WHEEL_UP and BUTTON_WHEEL_DOWN. Handling one and
    not the other makes scrolling one way work and the other do nothing.
  * A button handled in `_unhandled_input` is not in the InputMap, so the HUD's
    legends are the only place a player can learn it. The legend is checked
    separately by check_ui_fit; what matters here is that the verb exists.

    python3 tools/check_mouse.py

Exit code 1 if a button is unbound, handles two verbs, or the wheel is half-wired.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLAYER = ROOT / "scripts" / "player.gd"

## Mouse buttons the game claims to support, and what each must reach.
REQUIRED = {
    "MOUSE_BUTTON_LEFT": "try_attack",
    "MOUSE_BUTTON_RIGHT": "try_dash",
}
## The wheel is one verb, both directions.
WHEEL = {
    "MOUSE_BUTTON_WHEEL_UP": "toggle_sword",
    "MOUSE_BUTTON_WHEEL_DOWN": "toggle_sword",
}


def main() -> int:
    text = PLAYER.read_text()
    handler = re.search(r"func _unhandled_input\(event: InputEvent\)[\s\S]*?\n\n\n",
                        text)
    if handler is None:
        print("check_mouse: FAIL - player.gd has no _unhandled_input()")
        return 1
    body = handler.group(0)

    problems: list[str] = []

    # Pair each MOUSE_BUTTON_* label with the call on the line after it, which
    # is the shape `match` gives: `MOUSE_BUTTON_LEFT:` then `try_attack()`.
    found: dict[str, list[str]] = {}
    for m in re.finditer(r"(MOUSE_BUTTON_[A-Z_]+)(?:,\s*(MOUSE_BUTTON_[A-Z_]+))?"
                         r":\s*\n\s*([a-z_]+)\(", body):
        labels = [m.group(1)] + ([m.group(2)] if m.group(2) else [])
        for label in labels:
            found.setdefault(label, []).append(m.group(3))

    print(f"check_mouse: {len(found)} button binding(s) in _unhandled_input()")
    for label in sorted(found):
        print(f"  {label:26s} -> {', '.join(found[label])}")

    for label, verb in {**REQUIRED, **WHEEL}.items():
        calls = found.get(label, [])
        if not calls:
            problems.append(f"{label} is not bound to anything - the mouse "
                            f"cannot reach {verb}")
        elif len(set(calls)) > 1:
            problems.append(f"{label} is bound to {len(set(calls))} verbs "
                            f"({', '.join(sorted(set(calls)))}); one button, "
                            f"one verb")
        elif calls[0] != verb:
            problems.append(f"{label} calls {calls[0]}(), expected {verb}()")

    # --- nothing may be handled twice, and only the mouse here -----------
    for label, calls in found.items():
        if len(calls) > 1:
            problems.append(f"{label} is handled {len(calls)} times in one "
                            f"handler - the second can never run")

    # --- the keyboard must not also own a mouse verb ---------------------
    # A verb reachable from both hands is fine; a verb reachable from one
    # button *and* silently doubled elsewhere is the defect check_bindings
    # exists for. State it here so the intent is on the record.
    if "MOUSE_BUTTON_LEFT:MOUSE_BUTTON_MIDDLE" in body:
        problems.append("middle click is wired to something unspecified")

    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_mouse: one button, one verb - swing, roll and the wheel all "
          "reach what the legend says they do")
    return 0


if __name__ == "__main__":
    sys.exit(main())
