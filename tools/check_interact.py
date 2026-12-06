#!/usr/bin/env python3
"""Check that walking past a shrine cannot buy anything.

The shrine used to fire on `body_entered`: crossing the room to look at the
other altar spent a soul you had not chosen to spend. That is worse than a bug
about money - it takes a decision away from the player and turns the currency
into a hazard, so the correct behaviour is not "cheaper" or "rarer", it is "no
purchase without a press".

This gate enforces the whole chain, because any one link failing restores the
old behaviour:

  1. `shrine.gd` must NOT connect `body_entered`/`body_exited` anywhere.
  2. `shrine.gd` must expose BOTH `arm()` and `commit()`, and
     `purchase_requested` may only be emitted from `commit()` - never from
     `arm()`, and never from `_process()`.
  3. `main.gd` must only call `shrine.commit()` from its key handler, under a
     physical-key test, and only while PLAYING.
  4. The interact key must not also be a movement verb: it may not appear in
     `VERB_KEYS`. This is the "one control doing two things" defect.

    python3 tools/check_interact.py

Exit code 1 on any violation.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SHRINE = ROOT / "scripts" / "shrine.gd"
MAIN = ROOT / "scripts" / "main.gd"
PLAYER = ROOT / "scripts" / "player.gd"

INTERACT_KEY = "KEY_E"


def code_only(text: str) -> str:
    return "\n".join(line.split("#", 1)[0] for line in text.split("\n"))


def bodies(text: str) -> dict[str, str]:
    """func name -> body, for top-level (one-tab-indented) functions."""
    out: dict[str, str] = {}
    parts = re.split(r"^func (\w+)", text, flags=re.M)
    for i in range(1, len(parts) - 1, 2):
        out[parts[i]] = parts[i + 1]
    return out


def main() -> int:
    problems: list[str] = []

    shrine = code_only(SHRINE.read_text())
    main_src = code_only(MAIN.read_text())
    player = code_only(PLAYER.read_text())

    # 1. No tripwire.
    for word in ("body_entered", "body_exited", "area_entered"):
        if word in shrine:
            problems.append(
                f"shrine.gd still uses {word}: proximity must only ARM an altar, "
                f"never buy from it. That is what spent souls the player had not "
                f"chosen to spend.")

    # 2. arm / commit split, and the emit lives in commit only.
    fn = bodies(shrine)
    for wanted in ("arm", "commit"):
        if wanted not in fn:
            problems.append(f"shrine.gd is missing {wanted}()")
    if "purchase_requested" in fn.get("arm", ""):
        problems.append("shrine.gd arm() emits purchase_requested - arming must "
                        "be silent")
    if "purchase_requested" not in fn.get("commit", ""):
        problems.append("shrine.gd commit() does not emit purchase_requested, so "
                        "the interact press does nothing")
    for name, body in fn.items():
        if name in ("arm", "commit"):
            continue
        if "purchase_requested.emit" in body:
            problems.append(
                f"shrine.gd {name}() emits purchase_requested; the ONLY emitter "
                f"may be commit(), or a purchase can happen without a press")

    # 3. main.gd commits only from the key path.
    callers = [name for name, body in bodies(main_src).items()
               if "shrine.commit()" in body]
    if callers != ["_unhandled_input"]:
        problems.append(
            f"main.gd calls shrine.commit() from {callers or 'nowhere'}; it must "
            f"be called only from _unhandled_input(), on the interact press")
    if "_unhandled_input" not in main_src:
        problems.append("main.gd has no _unhandled_input() to read the press in")
    gui = bodies(main_src).get("_unhandled_input", "")
    if INTERACT_KEY not in gui:
        problems.append(f"main.gd _unhandled_input() never tests {INTERACT_KEY}")
    if "State.PLAYING" not in gui:
        problems.append("main.gd buys without checking State.PLAYING")

    # 4. The interact key is not also a verb.
    verbs = re.search(r"const VERB_KEYS: Dictionary = \{(.*?)\}", player, re.S)
    if verbs is None:
        problems.append("player.gd has no VERB_KEYS table")
    elif INTERACT_KEY in verbs.group(1):
        owner = re.search(r'"(\w+)"\s*:\s*' + INTERACT_KEY, verbs.group(1))
        problems.append(
            f"{INTERACT_KEY} is still bound to "
            f"'{owner.group(1) if owner else '?'}' in VERB_KEYS: one key would "
            f"leap AND buy, which is the one-control-two-things defect")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1
    print("check_interact: walking arms, pressing E buys, and nothing else can")
    return 0


if __name__ == "__main__":
    sys.exit(main())
