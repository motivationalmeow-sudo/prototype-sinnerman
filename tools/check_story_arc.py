#!/usr/bin/env python3
"""Keep the Sinnerman's story beats connected to the run's actual events.

This is a source-level content/placement check, not a substitute for playing
through the scenes in Godot. It prevents the central rope-and-tide story from
being reduced to an ending-only text card or detached from the room/boss beats.

    python3 tools/check_story_arc.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HUD = ROOT / "scripts" / "hud.gd"
MAIN = ROOT / "scripts" / "main.gd"


def function(source: str, name: str) -> str:
    match = re.search(
        rf"^func {re.escape(name)}\(.*?(?=^func |\Z)",
        source,
        re.M | re.S,
    )
    return match.group(0) if match else ""


def main() -> int:
    hud = HUD.read_text()
    main_source = MAIN.read_text()
    checks = {
        "opening introduces the tide and the rope": (
            "The tide took the road behind you." in hud
            and "You cut the rope once. You ran." in hud
        ),
        "room clears reveal the bell, rope, and choice in sequence": (
            all(line in function(main_source, "_on_wave_cleared") for line in (
                "A bell sounds beneath the surf.",
                "The rope burned through his hands.",
                "He could have pulled. He chose to let go.",
            ))
        ),
        "the final wave leads into the gate's bell and the Lord's accusation": (
            "The bell sounds again." in function(main_source, "_on_all_waves_cleared")
            and "The dead called it leaving." in function(main_source, "_summon_lord")
        ),
        "the ending acknowledges the choice without promising absolution": (
            "I remember the rope. I let go." in function(hud, "begin_ending")
            and "He asks for no pardon." in function(hud, "begin_ending")
        ),
        "ending dialogue remains player-paced": (
            "func advance_ending()" in hud
            and "ending_finished.emit()" in function(hud, "advance_ending")
        ),
    }
    failures = [label for label, passed in checks.items() if not passed]
    for label, passed in checks.items():
        print(("PASS" if passed else "FAIL") + " " + label)
    if failures:
        return 1
    print("check_story_arc: all story beats are wired to the run")
    return 0


if __name__ == "__main__":
    sys.exit(main())
