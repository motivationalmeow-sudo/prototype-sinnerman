#!/usr/bin/env python3
"""Validate the editable dialogue catalog and all scene/script references.

Run with: python3 tools/check_dialogue_catalog.py
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "data" / "dialogue.json"


def main() -> int:
    problems: list[str] = []
    try:
        payload = json.loads(CATALOG.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        print(f"FAIL cannot read dialogue catalog: {error}")
        return 1
    conversations = payload.get("conversations") if isinstance(payload, dict) else None
    if not isinstance(conversations, dict) or not conversations:
        print("FAIL root must contain a non-empty conversations object")
        return 1
    for conversation_id, lines in conversations.items():
        if not isinstance(conversation_id, str) or not conversation_id.strip():
            problems.append("conversation IDs must be non-empty strings")
        if not isinstance(lines, list) or not lines:
            problems.append(f"{conversation_id!r} must contain at least one line")
            continue
        for index, line in enumerate(lines, 1):
            if not isinstance(line, dict):
                problems.append(f"{conversation_id} line {index} must be an object")
                continue
            if not isinstance(line.get("speaker"), str) or not line["speaker"].strip():
                problems.append(f"{conversation_id} line {index} needs a speaker")
            if not isinstance(line.get("text"), str) or not line["text"].strip():
                problems.append(f"{conversation_id} line {index} needs non-empty text")

    references: set[str] = set()
    for path in [*ROOT.glob("scripts/*.gd"), *ROOT.glob("scenes/*.tscn")]:
        source = path.read_text(encoding="utf-8")
        references.update(re.findall(r'conversation_id\s*=\s*"([^"]+)"', source))
        references.update(re.findall(r'dialogue_catalog\.(?:lines|text|copy)\(\s*"([^"]+)"', source))
    for conversation_id in sorted(references - set(conversations)):
        problems.append(f"referenced conversation ID is missing: {conversation_id}")

    if problems:
        for problem in problems:
            print("FAIL " + problem)
        return 1
    print(f"check_dialogue_catalog: {len(conversations)} valid conversations; all static IDs resolve")
    return 0


if __name__ == "__main__":
    sys.exit(main())
