#!/usr/bin/env python3
"""Check story NPC placement and the contextual E-to-talk interaction.

This source-level gate does not replace running the scene in Godot. It checks
that every placed NPC points at a dialogue-catalog conversation, stands on
solid ground, and uses E without taking shrine purchases away.

    python3 tools/check_story_npcs.py
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
from level_scene import solids  # noqa: E402

LEVEL = ROOT / "scenes" / "level.tscn"
NPC_SCRIPT = ROOT / "scripts" / "story_npc.gd"
MAIN = ROOT / "scripts" / "main.gd"
CATALOG = ROOT / "data" / "dialogue.json"


def main() -> int:
    level = LEVEL.read_text()
    npc = NPC_SCRIPT.read_text()
    main_script = MAIN.read_text()
    catalog = json.loads(CATALOG.read_text()).get("conversations", {})
    blocks = re.findall(
        r'\[node name="(\w+)" type="Node3D" parent="StoryNPCs"\]\n'
        r'position = Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)\n'
        r'script = ExtResource\("7"\)\n'
        r'conversation_id = "([^"]+)"',
        level,
    )
    problems: list[str] = []
    if len(blocks) < 3:
        problems.append("level.tscn should author at least three talkable NPCs")
    floors = solids()
    for name, raw_x, raw_y, _raw_z, conversation_id in blocks:
        x, y = float(raw_x), float(raw_y)
        ground = [top for left, right, top in floors if left <= x <= right]
        if not ground or min(abs(y - top) for top in ground) > 0.02:
            problems.append(f"{name} is not placed on solid floor")
        if not catalog.get(conversation_id):
            problems.append(f"{name} references missing dialogue id {conversation_id}")
    if "dialogue_requested.emit(conversation_id)" not in npc:
        problems.append("StoryNPC.interact() does not emit its conversation id")
    if '"E  LISTEN"' not in npc or "func can_talk" not in npc:
        problems.append("NPCs have no proximity-gated E/listen prompt")
    if "npc.reset_for_run()" not in main_script:
        problems.append("talked-to NPCs cannot be heard again on a fresh run")
    interact = re.search(
        r"elif key\.physical_keycode == KEY_E and state == State\.PLAYING:(.*?)(?=\n\t\t\telif |\n\n)",
        main_script,
        re.S,
    )
    if interact is None or "npc.interact()" not in interact.group(1) \
            or "shrine.commit()" not in interact.group(1):
        problems.append("E does not route to either a nearby NPC or the shrine")
    if "npc.dialogue_requested.connect(_on_npc_dialogue)" not in main_script \
            or "dialogue_catalog.lines(conversation_id)" not in main_script \
            or "hud.begin_conversation(lines)" not in main_script:
        problems.append("NPC dialogue ids do not resolve to the shared conversation UI")
    if "_set_paused(true)" not in main_script or "dialogue_finished.connect(_on_conversation_finished)" not in main_script:
        problems.append("NPC conversations do not pause and resume gameplay")
    hud = (ROOT / "scripts" / "hud.gd").read_text()
    if "dialogue_finished.emit()" not in hud or "func close_dialogue()" not in hud:
        problems.append("optional conversation cannot finish or be dismissed cleanly")

    for problem in problems:
        print("FAIL " + problem)
    if problems:
        return 1
    print(f"check_story_npcs: {len(blocks)} NPCs on solid ground; every conversation id "
          "resolves; E talks nearby, otherwise E uses the shrine")
    return 0


if __name__ == "__main__":
    sys.exit(main())
