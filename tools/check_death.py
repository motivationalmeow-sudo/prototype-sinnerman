#!/usr/bin/env python3
"""Dying must actually happen, and a new floor must actually be new.

Death is the loop a roguelike player hits most, and nothing in this project
tested it. smoke_run.gd now plays it (die through take_damage, require DEAD,
press R, require a clean armed run), and this file covers what a single
playthrough cannot: the STATE OF THE FLAGS around it.

The bug this was written for: play_death() set _dying = true AFTER
`if _death_anim.is_empty(): return`. With no death sheet on disk the player
died without ever entering the dying state. `active` went false anyway, so he
stopped walking and looked roughly right from across the room - but the idle
pose kept breathing under the death panel, and _dying is the flag every verb
checks (leap, brace, attack, dash, walk, run). A missing PNG turned "he is
dead" into "he is standing very still".

That is the same class of failure as the missing swing sheet that silently
removed the game's only attack: the asset pipeline is allowed to be
incomplete, it is not allowed to change what the game DOES.

    python3 tools/check_death.py
"""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLAYER = ROOT / "scripts" / "player.gd"
MAIN = ROOT / "scripts" / "main.gd"


def strip_comments(source: str) -> str:
    out = []
    for line in source.split("\n"):
        quotes = 0
        cut = len(line)
        for i, ch in enumerate(line):
            if ch == '"':
                quotes += 1
            elif ch == "#" and quotes % 2 == 0:
                cut = i
                break
        out.append(line[:cut])
    return "\n".join(out)


def funcs(source: str) -> dict[str, str]:
    out: dict[str, str] = {}
    starts = [(m.group(1), m.end()) for m in
              __import__("re").finditer(r"^func (\w+)\(", source, 0x8)]
    for idx, (name, start) in enumerate(starts):
        end = starts[idx + 1][1] if idx + 1 < len(starts) else len(source)
        # back up to the start of the next `func` line, not past it
        if idx + 1 < len(starts):
            end = source.rindex("\nfunc ", start, end + 6)
        out[name] = source[start:end]
    return out


def main() -> int:
    problems: list[str] = []

    if not PLAYER.exists() or not MAIN.exists():
        print("FAIL player.gd or main.gd is missing")
        return 1

    player = strip_comments(PLAYER.read_text())
    main_code = strip_comments(MAIN.read_text())
    pf = funcs(player)
    mf = funcs(main_code)

    # 1. the dying flag must be set before the missing-sheet guard.
    death = pf.get("play_death", "")
    if "_dying = true" not in death:
        problems.append("player.gd play_death() never sets _dying: the player "
                        "would die without entering the dying state")
    else:
        dying_at = death.index("_dying = true")
        guard = death.find("_death_anim.is_empty()")
        if guard >= 0 and dying_at > guard:
            problems.append(
                "player.gd play_death() sets _dying AFTER the missing-sheet "
                "guard, so a missing death PNG leaves the flag false: he dies "
                "but keeps the idle pose under the death panel, and every verb "
                "that checks _dying still thinks he is alive")

    # 2. death must stop the fight.
    died = mf.get("_on_player_died", "")
    if "State.DEAD" not in died:
        problems.append("main.gd _on_player_died() does not set State.DEAD")
    if "director.active = false" not in died:
        problems.append("main.gd _on_player_died() does not stop the director: "
                        "the arena keeps spawning hounds behind the death panel "
                        "and a restart inherits them")
    if "_freeze_enemies" not in died:
        problems.append("main.gd _on_player_died() does not freeze the hounds: "
                        "one keeps walking into the body under the panel")

    # 3. _freeze_enemies must clear the TARGET, not just `active`.
    freeze = mf.get("_freeze_enemies", "")
    if "target = null" not in freeze:
        problems.append("main.gd _freeze_enemies() sets `active` but not "
                        "`target`: a hound still has somewhere to walk to")

    # 4. a restart has to re-arm the director. This is the one that produces a
    #    corridor with no fight in it, reported as "nothing happens".
    start = mf.get("start_run", "")
    if "director.reset()" not in start:
        problems.append("main.gd start_run() does not reset the director")
    if "director.active = true" not in start:
        problems.append(
            "main.gd start_run() does not re-arm the director. It is switched "
            "off when the player dies, so a run started from the death panel "
            "would be a corridor with no fight in it - and the player would "
            "report that the game does nothing")
    if "_clear_container(enemies_node)" not in start:
        problems.append("main.gd start_run() does not clear the enemies: a new "
                        "floor would begin with the previous fight still in it")
    for field in ("souls_collected", "run_time"):
        if f"{field} = 0" not in start:
            problems.append("main.gd start_run() does not reset " + field)

    # 5. the death panel has to arrive, and only while still dead.
    if "death_panel_delay" not in died:
        problems.append("main.gd _on_player_died() does not wait for the fall "
                        "before showing the panel: the animation is cut off")
    if "state != State.DEAD" not in died:
        problems.append(
            "main.gd _on_player_died() awaits the panel delay without "
            "re-checking the state: pressing R during the fall would show the "
            "death panel over a run that has already restarted")

    if problems:
        for p in problems:
            print("FAIL " + p)
        return 1
    print("check_death: dying enters the dying state, stops the fight and the "
          "director, and a restart comes back armed and clean")
    return 0


if __name__ == "__main__":
    sys.exit(main())
