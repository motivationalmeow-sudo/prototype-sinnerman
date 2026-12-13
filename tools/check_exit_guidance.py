#!/usr/bin/env python3
"""Ensure actionable exits are clearly signposted in every campaign finale."""

from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LEVEL = (ROOT / "scripts" / "level.gd").read_text(encoding="utf-8")
MAIN = (ROOT / "scripts" / "main.gd").read_text(encoding="utf-8")
LIGHT = (ROOT / "scripts" / "guide_light.gd").read_text(encoding="utf-8")


def function_body(source: str, name: str) -> str:
    match = re.search(rf"^func {re.escape(name)}\(.*?(?=^func |\Z)", source, re.M | re.S)
    return match.group(0) if match else ""


def main() -> int:
    problems: list[str] = []
    if 'lamp.add_to_group("exit_guides")' not in LEVEL:
        problems.append("portal-route lights are not registered as exit guides")
    if "func set_exit_guidance(active: bool)" not in LEVEL:
        problems.append("Level cannot activate the exit-guide lights")
    elif "child.set_goal_active(active)" not in function_body(LEVEL, "set_exit_guidance"):
        problems.append("Level does not relay guidance state to its guide lights")
    if "func set_goal_active(active: bool)" not in LIGHT:
        problems.append("GuideLight has no objective-cue state")
    elif "if _goal_active:" not in LIGHT or "goal_energy" not in LIGHT:
        problems.append("active objectives do not visibly strengthen the lights")

    waves_cleared = function_body(MAIN, "_on_all_waves_cleared")
    if "level.set_exit_guidance(true)" not in waves_cleared:
        problems.append("regular stages do not guide the player after the final wave")
    if "Exit through the open gate" not in waves_cleared:
        problems.append("the regular-stage objective does not name the next action")
    if "portal.open_portal()" not in waves_cleared:
        problems.append("regular-stage waves do not open the portal")

    lord_defeated = function_body(MAIN, "_on_lord_defeated")
    if "level.set_exit_guidance(true)" not in lord_defeated:
        problems.append("the boss finale does not guide the player to the exit")
    if "level.set_exit_guidance(false)" not in function_body(MAIN, "start_run"):
        problems.append("a fresh run does not restore ambient guide-light intensity")

    positions = re.search(r"var positions: Array\[float\] = \[(.*?)\]", LEVEL)
    values = [float(value) for value in re.findall(r"[\d.]+", positions.group(1))] if positions else []
    if len(values) < 4 or values != sorted(values) or values[-1] < 165.0:
        problems.append("exit guidance needs an ordered light trail ending near the portal")

    if problems:
        for problem in problems:
            print(f"FAIL check_exit_guidance: {problem}")
        return 1
    print("check_exit_guidance: opened exits give an explicit goal and a persistent light trail")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
