#!/usr/bin/env python3
"""Check that the gate is a fight, not a door.

The run used to end by walking into the gate: four rooms of fighting, then a win
panel. That is the one thing a vertical slice cannot get away with, because the
loop it just taught - read the tell, punish the recovery - is never asked for a
second time.

The chain that replaces it has four links, and any one of them failing restores
"walk into a door and win":

  1. the gate has THREE states and they are distinguishable: shut, lit (holding
     the Lord) and open. A two-state gate cannot express "awake but barred".
  2. a LIT gate summons; it does not emit the win signal. Two signals, one per
     state - emitting one for both is how the fight would be skipped.
  3. `_on_portal_entered()` (the win) must test `is_open`, so a lit gate cannot
     possibly end the run.
  4. the Lord must exist as a real body that can die, and main.gd must open the
     gate from HIS death - not from the last wave.

    python3 tools/check_ending.py

Exit code 1 on any violation.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAIN = ROOT / "scripts" / "main.gd"
PORTAL = ROOT / "scripts" / "exit_portal.gd"
LORD = ROOT / "scripts" / "lord.gd"
LORD_SCENE = ROOT / "scenes" / "lord.tscn"


def code(text: str) -> str:
    return "\n".join(line.split("#", 1)[0] for line in text.split("\n"))


def funcs(text: str) -> dict[str, str]:
    out: dict[str, str] = {}
    parts = re.split(r"^func (\w+)", text, flags=re.M)
    for i in range(1, len(parts) - 1, 2):
        out[parts[i]] = parts[i + 1]
    return out


def main() -> int:
    problems: list[str] = []
    portal = code(PORTAL.read_text())
    src = code(MAIN.read_text())

    if not LORD.exists() or not LORD_SCENE.exists():
        problems.append("the Lord has no script or no scene: the gate would "
                        "open onto nothing again")
        print("\n".join(f"FAIL {p}" for p in problems))
        return 1

    lord = code(LORD.read_text())
    fn = funcs(src)

    # 1. three states
    for state in ("is_open", "is_lit"):
        if f"var {state}" not in portal:
            problems.append(f"exit_portal.gd has no `{state}` - the gate cannot "
                            f"tell a lit gate from a shut or an open one")
    if "func set_lit" not in portal:
        problems.append("exit_portal.gd has no set_lit(): the wave-clear state "
                        "has nowhere to live")

    # 2. two signals, chosen by state
    #
    # The branch lives in _announce(), which is called on the way in AND when
    # the gate changes state under a player who is already inside. Looking only
    # at _on_body_entered() now misses it.
    emitted = portal
    if "player_arrived.emit" not in emitted:
        problems.append("exit_portal.gd never emits player_arrived: nothing "
                        "would summon the Lord")
    if "func _announce" not in portal:
        problems.append("exit_portal.gd has no _announce(): the gate can only "
                        "react to someone walking through its edge, so a state "
                        "change while the player is inside goes unannounced")
    else:
        announce = funcs(portal).get("_announce", "")
        if "is_open" not in announce or "is_lit" not in announce:
            problems.append("exit_portal.gd _announce() does not branch on "
                            "is_open/is_lit, so one gate state is being treated "
                            "as another")
    entered = funcs(portal).get("_on_body_entered", "")
    if "_announce()" not in entered:
        problems.append("exit_portal.gd _on_body_entered() does not call "
                        "_announce(): walking into the gate does nothing")

    # 2b. the gate must re-announce when it changes UNDER the player.
    #
    # body_entered is an edge. The player who kills the Lord is standing in the
    # gate, and the gate opens underneath him: the edge fired long ago, so
    # nothing announced the win and NO amount of standing there would finish the
    # run. Found by smoke_run.gd, which reached the open gate and the Lord was
    # dead and the state stayed PLAYING.
    opened = funcs(portal).get("open_portal", "")
    if "body_exited" not in portal:
        problems.append("exit_portal.gd never connects body_exited, so it cannot "
                        "know whether the player is inside the gate")
    if "_announce" not in opened:
        problems.append("exit_portal.gd open_portal() does not re-announce: a "
                        "player already standing in the gate when the Lord falls "
                        "can never finish the run, because body_entered fires "
                        "only on the way in and it already fired")

    # 3. the win must require an OPEN gate
    win = fn.get("_on_portal_entered", "")
    if "is_open" not in win:
        problems.append("main.gd _on_portal_entered() does not require an open "
                        "gate: standing in a lit gate would end the run")

    # 4. the gate opens from HIS death, not the last wave
    cleared = fn.get("_on_all_waves_cleared", "")
    regular_stage_exit = (
        "not campaign_stage.boss_stage" in cleared
        and "open_portal" in cleared
    )
    if "open_portal" in cleared and not regular_stage_exit:
        problems.append("only regular campaign stages may open the gate after waves; "
                        "boss stages must hold it for the Lord")
    if "set_lit" not in cleared:
        problems.append("main.gd _on_all_waves_cleared() does not light the gate")
    defeated = fn.get("_on_lord_defeated", "")
    if "open_portal" not in defeated:
        problems.append("main.gd _on_lord_defeated() does not open the gate, so "
                        "killing him achieves nothing")

    # the boss must be killable and must actually change the fight
    if "func hurt" not in lord:
        problems.append("lord.gd has no hurt(): he cannot take damage")
    if "signal defeated" not in lord:
        problems.append("lord.gd has no defeated signal for main.gd to open the "
                        "gate on")
    if "PHASE_CUTS" not in lord:
        problems.append("lord.gd has no phases: the fight has one note")

    # 5. the DOCS must describe that ending too
    #
    # Three separate places said the gate opens when the last hound falls,
    # which was true before the Lord existed and is now the opposite of the
    # design: the gate LIGHTS on the last hound and OPENS on his death. A
    # player reading the README would be told the wrong objective.
    stale = [
        "opens when the last hound falls",
        "opens when the last of them falls",
        "the gate opens when the last hound",
        "opens on the last kill",
        "the last hound of the last wave dies, the gate opens",
    ]
    for doc in (ROOT / "README.md", ROOT / "DESIGN.md"):
        text = doc.read_text()
        for phrase in stale:
            if phrase in text:
                problems.append(f"{doc.name} says '{phrase}', but the gate does "
                                f"not open on the last hound - it lights, and "
                                f"the Lord's death opens it")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1
    print("check_ending: the gate lights on the last hound, summons the Lord, "
          "opens only on his death, wins only when entered, and the docs agree")
    return 0


if __name__ == "__main__":
    sys.exit(main())
