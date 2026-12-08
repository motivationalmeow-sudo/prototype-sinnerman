#!/usr/bin/env python3
"""Check that the pause actually stops everything it says it stops.

There was no pause at all. Esc did nothing, alt-tab was the only way to leave the
window, and R restarted instantly and silently - a player who wanted to stop for
a second either died or threw the run away without meaning to.

Adding one is easy to get wrong, and wrong here fails quietly in four separate
ways, each of which looks like the game is fine until it is played:

  1. The run clock keeps running behind the card. main.gd gates its own
     _process on State.PLAYING, so this one is cheap to get right and easy to
     break: add a state and forget a branch.
  2. The hounds keep walking. Each Enemy, the Player and the WaveDirector have
     their own _physics_process and NONE of them read `state`. Switching `state`
     alone freezes the HUD and nothing else.
  3. The music keeps playing at full volume, or restarts from the top on resume
     instead of continuing.
  4. A message that was on screen when Esc went down expires behind the card.

This gate reads the code and asserts each of those is handled. It cannot run the
game; it checks that the mechanism is present and that the four owners are all
listed in one place, so a later edit that handles three of them is caught.

    python3 tools/check_pause.py

Exit code 1 on any owner left running.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAIN = ROOT / "scripts" / "main.gd"
PLAYER = ROOT / "scripts" / "player.gd"
HUD = ROOT / "scripts" / "hud.gd"
AUDIO = ROOT / "scripts" / "audio_manager.gd"


def strip_comments(source: str) -> str:
    return "\n".join(line.split("#", 1)[0] for line in source.split("\n"))


def pause_body(code: str) -> str:
    """The body of _set_paused(), comments removed."""
    m = re.search(r"func _set_paused\(paused: bool\) -> void:\n(.*?)(?=\nfunc |\Z)",
                  code, re.S)
    return m.group(1) if m else ""


def main() -> int:
    problems = []

    main_code = strip_comments(MAIN.read_text())
    player_code = strip_comments(PLAYER.read_text())
    hud_code = strip_comments(HUD.read_text())
    audio_code = strip_comments(AUDIO.read_text())

    # --- the state exists and Esc is bound to it -------------------------
    if not re.search(r"enum State \{[^}]*\bPAUSED\b", main_code):
        problems.append(
            "main.gd: State has no PAUSED member. A pause that reuses MENU or "
            "PLAYING will be indistinguishable from them in every branch that "
            "asks what is going on")
    if "KEY_ESCAPE" not in main_code:
        problems.append(
            "main.gd: no KEY_ESCAPE handler. Esc is the first key anyone "
            "reaches for when a game will not let go of the screen")

    body = pause_body(main_code)
    if body == "":
        problems.append("main.gd: there is no _set_paused() to check")
    else:
        # --- 1. and 2. every owner must be named in the one function ------
        # Counted as a pair because stopping `state` without the `active` flags
        # is the specific half-fix that looks like it works.
        owners = {
            "player.active": "the player keeps his own _physics_process",
            "director.active": "the wave director keeps spawning behind the card",
            "_freeze_enemies()": "the hounds keep walking (check_enemies.py "
                                 "proves each one obeys `active`)",
            "hud.show_pause_panel()": "nothing is drawn, so the screen looks "
                                      "frozen by accident rather than on purpose",
            "audio.set_paused": "the music and any ringing effect carry on",
            "hud.set_time_frozen": "the HUD message timer expires behind the card",
        }
        for needle, why in owners.items():
            if needle not in body:
                problems.append(
                    f"main.gd::_set_paused() never touches {needle!r} - {why}")

        # --- 3. and unpausing must restore BOTH halves -------------------
        resume = body[body.find("else:"):] if "else:" in body else ""
        for needle, why in (("player.active = true", "the player stays frozen "
                             "after resume"),
                            ("director.active = true", "the director never "
                             "spawns again"),
                            ("hud.hide_pause_panel()", "the card never comes "
                             "down"),
                            ("audio.set_paused(false)", "the audio stays frozen")):
            if needle not in resume:
                problems.append(
                    f"main.gd::_set_paused(false) never does {needle!r} - {why}")

        # Hounds are frozen by _freeze_enemies(), which clears their target, so
        # resuming has to hand them back. Nothing else does.
        if "enemy.target = player" not in body:
            problems.append(
                "main.gd::_set_paused(false) does not re-target the live hounds. "
                "_freeze_enemies() sets `target = null`, and _freeze_enemies() is "
                "the death path's helper - a hound brought back without a target "
                "stands still with its own `active` true, which reads as a hound "
                "that has stopped caring")

    # --- 4. the pause must not drop a mid-jump player --------------------
    # `active` already means "not being driven", and its branch applies gravity.
    # Pausing mid-jump through that branch lands the character on the ground
    # while the card says nothing has moved.
    if "is_paused" not in player_code:
        problems.append(
            "player.gd: no is_paused flag. Pausing by clearing `active` alone "
            "runs the menu branch, which applies gravity and resets the pose - a "
            "player paused mid-jump comes back standing on the floor")
    elif not re.search(r"if not active and is_paused:\s*\n\s*return", player_code):
        problems.append(
            "player.gd::_physics_process does not return early when paused, so "
            "the frozen player still integrates gravity and drifts downward")

    # --- 5. audio freezes the head, it does not duck the volume ----------
    if "stream_paused" not in audio_code:
        problems.append(
            "audio_manager.gd: pause does not set stream_paused, so the bed "
            "either carries on or has to be restarted - a paused chase loop must "
            "resume mid-phrase, not from the top")

    # --- 6. the HUD's message clock is stopped --------------------------
    if "set_time_frozen" not in hud_code:
        problems.append(
            "hud.gd: no set_time_frozen(), so a HUD message expires while the "
            "world is paused")
    elif not re.search(r"if _message_frozen:\s*\n\s*return", hud_code):
        problems.append(
            "hud.gd::_process does not respect _message_frozen, so the message "
            "timer keeps counting behind the pause card")

    # --- 7. starting a run must clear every switch the pause set --------
    start = re.search(r"func start_run\(\) -> void:\n(.*?)(?=\nfunc |\Z)",
                      main_code, re.S)
    if start is None:
        problems.append("main.gd: cannot find start_run() to check")
    else:
        for needle in ("audio.set_paused(false)", "hud.set_time_frozen(false)",
                       "player.is_paused = false"):
            if needle not in start.group(1):
                problems.append(
                    f"main.gd::start_run() does not do {needle!r}. A run can be "
                    f"started FROM the pause card, and leaving any of these set "
                    f"starts a new run with the audio frozen, the HUD clocks "
                    f"stopped or the player unable to move")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1

    print("check_pause: Esc pauses and resumes; state, player, hounds, director, "
          "audio, HUD clocks and both restart paths all handled")
    return 0


if __name__ == "__main__":
    sys.exit(main())
