#!/usr/bin/env python3
"""Keep the story content in the editable catalog and wired to game events.

This source-level gate checks content and placement, not runtime rendering; Godot
playtesting is still required for the full presentation.

    python3 tools/check_story_arc.py
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HUD = ROOT / "scripts" / "hud.gd"
MAIN = ROOT / "scripts" / "main.gd"
CATALOG = ROOT / "data" / "dialogue.json"


def function(source: str, name: str) -> str:
    match = re.search(
        rf"^func {re.escape(name)}\(.*?(?=^func |\Z)",
        source,
        re.M | re.S,
    )
    return match.group(0) if match else ""


def texts(catalog: dict, key: str) -> str:
    entries = catalog.get(key, [])
    if not isinstance(entries, list):
        return ""
    return "\n".join(str(entry.get("text", "")) for entry in entries
                     if isinstance(entry, dict))


def main() -> int:
    hud = HUD.read_text()
    main_source = MAIN.read_text()
    catalog = json.loads(CATALOG.read_text()).get("conversations", {})
    wave_clear = function(main_source, "_on_wave_cleared")
    checks = {
        "opening story is editable in the catalog": (
            "Where you gonna run to?" in texts(catalog, "menu.intro")
            and 'dialogue_catalog.copy(' in function(main_source, "_ready")
        ),
        "room clears reveal the bell, rope, and choice in sequence": (
            all(key in wave_clear for key in (
                "memory.bell", "memory.rope", "memory.choice"))
            and all(texts(catalog, key) for key in (
                "memory.bell", "memory.rope", "memory.choice"))
        ),
        "the gate and Lord dialogue are catalog-driven": (
            all(key in catalog for key in (
                "gate.lit", "lord.arrival", "lord.summons"))
            and 'dialogue_catalog.text("gate.lit")' in function(
                main_source, "_on_all_waves_cleared")
            and 'dialogue_catalog.text("lord.arrival")' in function(
                main_source, "_summon_lord")
        ),
        "NPC and ending conversations live in the same catalog": (
            all(key in catalog for key in (
                "npc.passenger", "npc.witness", "npc.bellkeeper", "ending.epilogue"))
            and 'dialogue_catalog.lines("ending.epilogue")' in main_source
            and "dialogue_catalog.lines(conversation_id)" in main_source
        ),
        "the ending acknowledges the choice without promising absolution": (
            "I remember the rope. I let go." in texts(catalog, "ending.epilogue")
            and "He asks for no pardon." in texts(catalog, "ending.epilogue")
        ),
        "all dialogue remains player-paced": (
            "func advance_dialogue()" in hud
            and "func dialogue_active()" in hud
            and "ending_finished.emit()" in function(hud, "advance_dialogue")
        ),
    }
    failures = [label for label, passed in checks.items() if not passed]
    for label, passed in checks.items():
        print(("PASS" if passed else "FAIL") + " " + label)
    if failures:
        return 1
    print("check_story_arc: catalog content and narrative event wiring are valid")
    return 0


if __name__ == "__main__":
    sys.exit(main())
