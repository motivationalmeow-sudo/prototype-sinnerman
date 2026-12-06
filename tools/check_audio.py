#!/usr/bin/env python3
"""Every sound the game asks for must exist, and the quiet holes must be known.

Two silent failures this catches, both of which ship without an error:

1. `audio.play("jump")` for a name that is not in SOUND_PATHS. AudioManager
   deliberately skips missing sounds, so a typo or a forgotten entry is silence
   rather than a crash - which is exactly why it survives testing.
2. A player signal that fires a moment that should be heard but was never
   connected. `jumped` and `landed` existed and were unconnected for rounds:
   the whole jump was silent, and nothing anywhere said so.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
AUDIO = ROOT / "scripts" / "audio_manager.gd"
MAIN = ROOT / "scripts" / "main.gd"
PLAYER = ROOT / "scripts" / "player.gd"

# Signals that are moments, not state changes: if one of these fires the player
# should hear it. Anything not listed is allowed to be silent on purpose.
AUDIBLE_SIGNALS = {"jumped", "landed", "dashed", "hit", "died", "vaulted",
                   "smoted", "brace_absorbed"}


def strip_comments(source: str) -> str:
    return re.sub(r"(?m)(?<!\\)#.*$", "", source)


def declared(const_name: str, text: str) -> set[str]:
    code = strip_comments(text)
    block = re.search(rf"const {const_name}\s*(?::=|=)[^\n]*\{{([^}}]*)\}}", code, re.S)
    if block is None:
        return set()
    return set(re.findall(r'"(\w+)"\s*:', block.group(1)))


def check() -> list[str]:
    problems: list[str] = []
    audio_src = AUDIO.read_text()
    main_src = MAIN.read_text()

    sounds = declared("SOUND_PATHS", audio_src)
    music = declared("MUSIC_PATHS", audio_src)

    # --- 1. every play() target is a declared sound ----------------------
    for m in re.finditer(r'audio\.play\(\s*"(\w+)"', strip_comments(main_src)):
        if m.group(1) not in sounds:
            problems.append(f"main.gd: plays '{m.group(1)}', which is not in "
                            f"SOUND_PATHS - it will be silent, not an error")

    for m in re.finditer(r'audio\.play_music\(\s*"(\w+)"', strip_comments(main_src)):
        if m.group(1) not in music:
            problems.append(f"main.gd: plays music '{m.group(1)}', which is not "
                            f"in MUSIC_PATHS - it will be silent")

    # --- 2. every declared sound is actually used ------------------------
    used = set(re.findall(r'audio\.play\(\s*"(\w+)"', strip_comments(main_src)))
    for name in sorted(sounds - used):
        problems.append(f"'{name}' is declared in SOUND_PATHS but never played")

    # --- 3. the files exist ----------------------------------------------
    for const_name, names in (("SOUND_PATHS", sounds), ("MUSIC_PATHS", music)):
        block = re.search(rf"const {const_name}\s*(?::=|=)[^\n]*\{{([^}}]*)\}}",
                          strip_comments(audio_src), re.S)
        for path in re.findall(r'"(res://[^"]+)"', block.group(1)):
            if not (ROOT / path.replace("res://", "")).exists():
                problems.append(f"{const_name} points at {path}, which is not "
                                f"in the repo - it would be skipped silently")

    # --- 4. audible signals are connected --------------------------------
    player_src = strip_comments(PLAYER.read_text())
    signals = set(re.findall(r"^signal\s+(\w+)", player_src, re.M))
    connected = set(re.findall(r"player\.(\w+)\.connect", strip_comments(main_src)))
    missing = (signals & AUDIBLE_SIGNALS) - connected
    for name in sorted(missing):
        problems.append(f"player signal '{name}' is never connected, so that "
                        f"moment is silent")

    return problems


def main() -> int:
    for path in (AUDIO, MAIN, PLAYER):
        if not path.exists():
            print(f"check_audio: missing {path.relative_to(ROOT)}")
            return 1
    problems = check()
    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_audio: every sound exists, is used, and every audible moment "
          "is connected")
    return 0


if __name__ == "__main__":
    sys.exit(main())
