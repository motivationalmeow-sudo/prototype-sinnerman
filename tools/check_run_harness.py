#!/usr/bin/env python3
"""Check that the run harness still tests the whole run.

`tools/smoke_run.gd` plays a full run in CI: start, pause, four waves, the gate
lighting, the Lord, the gate opening, the win. It exists because nothing in this
project had ever verified that a run can be *finished* - every other gate loads,
parses or drives an animation, and all of them stay green while a player stands
in a room that will not open.

A harness that quietly stops testing is worse than none, because it is green and
it is believed. This gate reads the harness and requires that it still:

  * starts a run and checks the clock (a game that loads and does not start),
  * pauses mid-run and checks the world stopped (the pause that only switches
    `state`, which leaves the hounds walking),
  * clears EVERY wave - not "some" - and checks the gate lights,
  * summons and kills the Lord, and checks the gate OPENS,
  * walks into the gate and checks the state becomes WIN.

It also checks the stage table in the harness covers every stage the harness can
enter, so a renamed stage cannot silently skip a check by falling through to the
default arm.

    python3 tools/check_run_harness.py

Exit code 1 if any link in the run is no longer under test.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HARNESS = ROOT / "tools" / "smoke_run.gd"
WORKFLOW = ROOT / ".github" / "workflows" / "gates.yml"

## Each link is (what it proves, a pattern that must appear in the harness).
## Patterns are deliberately about the ASSERTION rather than the mechanism, so
## the harness can be restructured freely and only a lost check fails here.
LINKS = {
    "starts a run and checks the clock":
        r'if clock <= 0.0:',
    "pauses and checks the player stopped":
        r'if bool\(_player\.get\("active"\)\):',
    "pauses and checks the director stopped":
        r'if bool\(_director\.get\("active"\)\):',
    "resumes back into PLAYING":
        r'_state_name\("PLAYING"\)',
    # Stronger than "the counter reached the last wave": the director must say
    # it finished. Counting kills was not enough - it moved on 0.7 s before the
    # director emitted all_waves_cleared, so the gate was judged too early and
    # reported broken while it was fine.
    "clears every wave and waits for the director to finish":
        r'not _director_flag\("active"\)[^\n]*\n[^\n]*not _director_flag\("waiting_for_arena"\)',
    "requires the gate to light when the last wave dies":
        r'bool\(portal\.get\("is_lit"\)\)',
    "requires the lit gate to summon the Lord":
        r'_main\.get\("_lord"\)',
    "requires the Lord's death to OPEN the gate":
        r'bool\(portal\.get\("is_open"\)\)',
    "requires the win state after walking into the open gate":
        r'_state_name\("WIN"\)',
}


def main() -> int:
    problems: list[str] = []

    if not HARNESS.exists():
        print("FAIL tools/smoke_run.gd is missing: nothing plays a run")
        return 1

    code = HARNESS.read_text()
    # Strip comments: a link that is only described in a comment is not tested,
    # and this file's own docstring lists all of them.
    stripped = "\n".join(line.split("#", 1)[0] for line in code.split("\n"))

    for what, pattern in LINKS.items():
        if re.search(pattern, stripped) is None:
            problems.append(
                f"tools/smoke_run.gd no longer {what}. That link in the run is "
                f"now unverified, and the build will stay green while a player "
                f"cannot get past it")

    # --- the stage table must be complete ------------------------------
    table = re.search(r"const STAGES := \{(.*?)\n\}", stripped, re.S)
    if table is None:
        problems.append("tools/smoke_run.gd has no STAGES table to check")
    else:
        defined = set(re.findall(r'"(\w+)": "(_stage_\w+)"', table.group(1)))
        entered = set(re.findall(r'_enter\("(\w+)"\)', stripped))
        entered.add("start")
        missing = entered - {name for name, _ in defined}
        if missing:
            problems.append(
                f"tools/smoke_run.gd enters stage(s) {sorted(missing)} that are "
                f"not in STAGES: the dispatch falls through to the default arm "
                f"and the run ends early without an error")
        implemented = set(re.findall(r"^func (_stage_\w+)\(", stripped, re.M))
        unbuilt = {fn for _, fn in defined} - implemented
        if unbuilt:
            problems.append(
                f"tools/smoke_run.gd lists stage handler(s) {sorted(unbuilt)} in "
                f"STAGES but never defines them")

    # --- handlers are dispatched on the HARNESS, not the game ------------
    # The harness's stage handlers are methods of the SceneTree script. Calling
    # them on the main scene node raised "Nonexistent function" every single
    # tick, which the engine printed and treated as an ordinary return, so the
    # run sat still until the timeout instead of failing. One character.
    if re.search(r'\bbool\(call\(str\(handler\)\)\)', stripped) is None:
        target = re.search(r'\bbool\((\w+)\.call\(str\(handler\)\)\)', stripped)
        via = f"{target.group(1)}.call()" if target else "no dispatch at all"
        problems.append(
            f"tools/smoke_run.gd dispatches stage handlers through {via}, but the "
            f"handlers are methods of this harness, not of that object: every "
            f"stage would raise 'Nonexistent function' and the run would stall "
            f"until the timeout instead of failing")

    # --- every ending must REPORT ---------------------------------------
    # The harness's worst possible bug, and the one it actually had: _finish()
    # was called only from _initialize(), so a completed run returned `true`
    # from _process and the SceneTree stopped silently - no summary, no FAIL
    # line, exit code zero. Green while measuring nothing.
    #
    # Asserted structurally: _finish() must be reachable from the dispatch, and
    # a stage that appends a failure must also be able to end the run.
    # The DISPATCH must report, not just "somewhere in the file". The timeout
    # path also calls _finish(_fail), so testing for the call alone passed while
    # the normal completion path had been gutted - the exact bug this check
    # exists for. Look at the dispatch specifically: a handler returning true
    # has to be followed by _finish.
    dispatch = re.search(r'func _process\(delta: float\) -> bool:\n(.*?)(?=\nfunc )',
                         stripped, re.S)
    if dispatch is None:
        problems.append("tools/smoke_run.gd has no _process to dispatch stages")
    else:
        body = dispatch.group(1)
        if not re.search(r'bool\(call\(str\(handler\)\)\):\s*\n\s*_finish\(_fail\)',
                         body):
            problems.append(
                "tools/smoke_run.gd's dispatch does not call _finish(_fail) when a "
                "stage reports the run is over: the SceneTree would stop with no "
                "summary and exit code zero, so a broken run would go GREEN")
    if not re.search(r'_finish\(_fail\)', stripped):
        problems.append(
            "tools/smoke_run.gd never calls _finish(_fail) at all: nothing would "
            "ever print a summary or set a non-zero exit code")
    failing_stages = set(re.findall(
        r"func (_stage_\w+)\(\) -> bool:\n(?:(?!\nfunc ).)*?_fail\.append",
        stripped, re.S))
    silent = set(re.findall(
        r"func (_stage_\w+)\(\) -> bool:\n(?:(?!\nfunc ).)*?return true",
        stripped, re.S))
    for name in sorted(failing_stages):
        if name not in silent:
            problems.append(
                f"tools/smoke_run.gd::{name} appends a failure but can never "
                f"return true, so the run cannot end from there - it will hang "
                f"until the timeout instead of reporting what broke")

    # --- every property it reads must EXIST -----------------------------
    # The harness reads game state by name: `_main.get("run_time")`,
    # `_director.get("wave_index")`. Node.get() on a name that does not exist
    # returns null and does not error, so a renamed property turns a check into
    # a no-op that passes - the harness would report a successful run while
    # measuring nothing. This happened once already with total_waves(), which is
    # a method and silently yielded -1.
    reads = set(re.findall(r'\.get\("(\w+)"\)', stripped))
    reads |= set(re.findall(r'\.call\("(\w+)"', stripped))
    sources = {
        "main.gd": ROOT / "scripts" / "main.gd",
        "player.gd": ROOT / "scripts" / "player.gd",
        "wave_director.gd": ROOT / "scripts" / "wave_director.gd",
        "exit_portal.gd": ROOT / "scripts" / "exit_portal.gd",
        # The harness calls hurt() on hounds and reads `dead` from them; leaving
        # enemy.gd out of this list made the gate report both as undeclared.
        "enemy.gd": ROOT / "scripts" / "enemy.gd",
        "lord.gd": ROOT / "scripts" / "lord.gd",
    }
    declared: set[str] = set()
    for path in sources.values():
        text = path.read_text()
        declared |= set(re.findall(r"^(?:@export\s+)?var\s+(\w+)", text, re.M))
        declared |= set(re.findall(r"^(?:@export\s+)?var\s+(\w+):", text, re.M))
        declared |= set(re.findall(r"^func\s+(\w+)\(", text, re.M))
        declared |= set(re.findall(r"^const\s+(\w+)", text, re.M))
    # Engine members the harness legitimately reaches through get().
    engine = {"global_position", "position", "state", "visible"}
    for name in sorted(reads - declared - engine):
        problems.append(
            f"tools/smoke_run.gd reads '{name}', which no game script declares. "
            f"Node.get() on a missing name returns null WITHOUT an error, so the "
            f"check that uses it silently passes while measuring nothing")

    # --- the exit-time resource count is a known, explained number -------
    #
    # Godot prints "N resources still in use at exit" for class-level preload()
    # references, which a freed node does not release because the SCRIPT holds
    # them. main.gd preloads four scenes, and the count is four. That makes the
    # number meaningful: if it changes, either a new preload was added (fine,
    # update this) or the harness started leaking the game (not fine), and the
    # two must not look the same.
    main_code = (ROOT / "scripts" / "main.gd").read_text()
    preloads = len(re.findall(r"^const\s+\w+\s*:?=\s*preload\(", main_code, re.M))
    if not re.search(r"FREE_AT_EXIT\s*:=\s*" + str(preloads), stripped):
        problems.append(
            f"scripts/main.gd preloads {preloads} scenes, but tools/smoke_run.gd "
            f"does not expect exactly that many resources live at exit. The "
            f"engine's 'N resources still in use' line is either a new preload or "
            f"the harness leaking the game, and those must not be confused")

    # --- CI must actually run it ---------------------------------------
    if not WORKFLOW.exists():
        problems.append(".github/workflows/gates.yml is missing")
    elif "smoke_run.gd" not in WORKFLOW.read_text():
        problems.append(
            ".github/workflows/gates.yml does not run tools/smoke_run.gd: the "
            "harness exists and nothing calls it, which is exactly the state "
            "this gate was written to prevent")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1

    print(f"check_run_harness: {len(LINKS)} links still under test "
          f"(start, pause, waves, gate, Lord, win) and CI runs the harness")
    return 0


if __name__ == "__main__":
    sys.exit(main())
