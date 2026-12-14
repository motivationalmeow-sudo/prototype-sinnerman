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
  * walks into the gate and checks the state becomes WIN,
  * advances the five ending dialogue beats and checks the results panel.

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
    "runs in non-persistent stage-test mode":
        r'_main\.set\("test_stage", _main\.get\("campaign_stage"\)\)',
    "starts a run and checks the clock":
        r'if clock <= 0.0:',
    "pauses and checks the player stopped":
        r'if bool\(_player\.get\("active"\)\):',
    "pauses and checks the director stopped":
        r'if bool\(_director\.get\("active"\)\):',
    "resumes back into PLAYING":
        r'_state_name\("PLAYING"\)',
    "checks the initial objective in the runtime harness":
        r'_check_objective\("run start", "Reach the first arena"\)',
    "checks the combat objective in the runtime harness":
        r'_check_objective\("active combat", "Defeat the hounds"\)',
    "checks the final gate objective in the runtime harness":
        r'_check_objective\("open gate", "Exit through the open gate"\)',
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
    "requires all five ending dialogue beats":
        r'ending_lines\.size\(\) != 5',
    "advances the dialogue and requires the results panel":
        r'hud\.call\("advance_ending"\)[\s\S]*?not win_panel\.visible',
    # The other half of a roguelike, and the loop a player hits most often.
    "kills the player through the game's own damage path":
        r'_player\.call\("take_damage"',
    "stops the fight when the player dies":
        r'_director_flag\("active"\)',
    "requires the death state, not merely zero hp":
        r'_state_name\("DEAD"\)',
    "restarts from the death panel":
        r'_main\.call\("start_run"\)',
    "requires the restarted run to be armed and alive":
        r'bool\(_player\.get\("active"\)\)',
}



def split_top(inner: str) -> list[str]:
    """Split a GDScript argument list on commas at bracket depth 0.

    Naive splitting breaks on `take_damage(a + Vector3(2.0, 0.0, 0.0))`, which
    is one argument containing two commas - and an early version of this check
    reported that call as passing three.
    """
    parts: list[str] = []
    depth = 0
    cur = ""
    for ch in inner:
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        if ch == "," and depth == 0:
            parts.append(cur)
            cur = ""
        else:
            cur += ch
    if cur.strip():
        parts.append(cur)
    return [p.strip() for p in parts if p.strip()]


def signatures(source: str) -> dict[str, tuple[int, int]]:
    """name -> (required args, total args) for every func in a script."""
    out: dict[str, tuple[int, int]] = {}
    for m in re.finditer(r"^func\s+(\w+)\s*\(", source, re.M):
        name = m.group(1)
        i = m.end() - 1
        depth = 0
        start = i
        while i < len(source):
            if source[i] == "(":
                depth += 1
            elif source[i] == ")":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        params = split_top(source[start + 1:i])
        out[name] = (sum(1 for q in params if "=" not in q), len(params))
    return out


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
        # The `_stage_` prefix has to MEAN "this is a stage": a helper called
        # _stage_age() was sitting in that namespace, one refactor away from
        # being entered by name and dispatched as though it were a step.
        stray = implemented - {fn for _, fn in defined}
        if stray:
            problems.append(
                f"tools/smoke_run.gd defines {sorted(stray)} with the _stage_ "
                f"prefix but does not register it in STAGES: the prefix means "
                f"'this is a step', so a helper named like one will eventually "
                f"be dispatched as one")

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

    # --- waiting for a DELAY must come from the delay, not a tick count ---
    #
    # _stage_dead used to wait SETTLE * 8 = 48 ticks for a panel that main.gd
    # holds back by death_panel_delay = 0.95 s. At 60 fps that is 0.8 s, so the
    # panel was never up when it was judged and the restart fired before it
    # could appear: the entire death screen went untested by a stage that
    # reported having checked it. At 20 fps, 48 ticks is 2.4 s and the number
    # means nothing. A wait for a duration has to be expressed as a duration.
    if "death_panel_delay" not in stripped:
        problems.append(
            "tools/smoke_run.gd waits for the death panel without reading "
            "main.gd's death_panel_delay. A hardcoded tick count drifts from "
            "the delay it is waiting on, and silently judges the panel too "
            "early - which is exactly what happened")

    # --- the death path must reach a LIVE player -------------------------
    # take_damage() returns immediately when `not active`, and winning sets
    # active = false. Biting a won game to death therefore does nothing, and the
    # stage reported it as the game's fault rather than the harness's. Starting
    # a live run first is what makes the death real.
    if not re.search(r'_stage_death\(\) -> bool:\n(?:(?!\nfunc ).)*?start_run', stripped, re.S):
        problems.append(
            "tools/smoke_run.gd kills the player without starting a live run "
            "first. take_damage() is a no-op on an inactive player and winning "
            "sets active = false, so the death would silently never happen")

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
    reads |= set(re.findall(r'\.set\("(\w+)"', stripped))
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
        # The harness reads the death card's visibility off the HUD.
        "hud.gd": ROOT / "scripts" / "hud.gd",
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

    # --- every METHOD it calls must exist, and take that many args --------
    #
    # This is the blind spot the property check left open, and it is the more
    # dangerous half: `x.get("nmae")` returns null and the comparison quietly
    # fails, but `x.call("hurt")` with the wrong arity raises a SCRIPT ERROR -
    # which the CI step now treats as fatal, so a typo here is a red build
    # discovered after a round trip that a static read could have caught.
    #
    # Arity matters as much as the name: hurt() takes (damage, from_x,
    # knockback, stun = -1), so calling it with two arguments is a typo that
    # only the engine would have found.
    all_sigs: dict[str, tuple[int, int]] = {}
    for path in sources.values():
        all_sigs.update(signatures(path.read_text()))
    call_sites = 0
    for m in re.finditer(r'(\w+)\.call\("(\w+)"', stripped):
        owner, method = m.group(1), m.group(2)
        i = m.end()
        depth = 1
        j = i
        while j < len(stripped) and depth > 0:
            if stripped[j] == "(":
                depth += 1
            elif stripped[j] == ")":
                depth -= 1
            j += 1
        args = split_top(stripped[i:j - 1])
        call_sites += 1
        if method not in all_sigs:
            problems.append(
                f"tools/smoke_run.gd calls {owner}.call(\"{method}\"): no game "
                f"script declares a function by that name, so the engine will "
                f"raise SCRIPT ERROR the moment the stage runs")
            continue
        required, total = all_sigs[method]
        if not required <= len(args) <= total:
            problems.append(
                f"tools/smoke_run.gd calls {owner}.call(\"{method}\") with "
                f"{len(args)} argument(s), but {method}() takes {required} to "
                f"{total}: the engine raises on the call, not on the assertion")

    # --- every harness CI runs must prove it finished --------------------
    #
    # This is the lesson smoke_run.gd taught twice, so it applies to every
    # engine harness and not just that one:
    #
    #   * a SCRIPT ERROR does not make the engine exit non-zero, so an exit code
    #     cannot see a harness that crashed its way through;
    #   * exiting zero does not mean the check was reached - it is also what a
    #     script does when it stops early with nothing recorded.
    #
    # The animation harness had neither guard for as long as it has existed.
    # Rather than remember to add them by hand next time, require them here.
    #
    # Checked PER STEP, not across the file: both guards existing somewhere is
    # not the same as each step having them, and an earlier version of this
    # check passed while a step had none, because a neighbouring step had both.
    #
    # Checked PER STEP, not across the file: both guards existing somewhere is
    # not the same as each step having them, and an earlier version of this
    # check passed while a step had none, because a neighbouring step had both.
    # The steps are read through the YAML, not by splitting on indentation -
    # a step that merely MENTIONS a harness name (the parse step does) was
    # being treated as one that runs it.
    try:
        import yaml
        workflow = yaml.safe_load(WORKFLOW.read_text())
        steps = (workflow.get("jobs") or {}).get("gates", {}).get("steps", [])
    except Exception as exc:                           # noqa: BLE001
        # FAIL, do not skip. A gate that cannot read its input and skips is the
        # same shape of lie as a font-measuring gate that falls back to an
        # estimate: it passes for the wrong reason and nobody looks. pyyaml is
        # installed by the workflow for exactly this.
        problems.append(f"could not read the steps out of gates.yml ({exc})")
        steps = []
    harnesses = {"smoke_run.gd": "smoke_run: WON",
                 "smoke_animation.gd": "smoke_animation: DONE"}
    seen: set[str] = set()
    for step in steps:
        run = step.get("run") or ""
        for script, marker in harnesses.items():
            # It RUNS the harness: the filename appears in a command, i.e. as a
            # word --script <path>, not merely somewhere in the block.
            if not re.search(r"--script\s+\S*" + re.escape(script), run):
                continue
            seen.add(script)
            label = step.get("name", "(unnamed step)")
            if f'! grep -q "{marker}"' not in run and f"! grep -q '{marker}'" not in run:
                problems.append(
                    f"the CI step {label!r} runs {script} but does not require "
                    f"its completion marker ({marker!r}). It passes whenever the "
                    f"process exits 0, which is also what a harness does when it "
                    f"stops early - green while measuring nothing")
            if 'grep -q "SCRIPT ERROR"' not in run:
                problems.append(
                    f"the CI step {label!r} runs {script} but does not treat "
                    f"SCRIPT ERROR as fatal. Godot prints errors and still exits "
                    f"0, so a harness that raised on every tick would pass")
    for script in harnesses:
        if script not in seen:
            problems.append(f".github/workflows/gates.yml never runs {script}")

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
          f"(start, pause, waves, gate, Lord, win; death and restart) and CI "
          f"runs the harness")
    return 0


if __name__ == "__main__":
    sys.exit(main())
