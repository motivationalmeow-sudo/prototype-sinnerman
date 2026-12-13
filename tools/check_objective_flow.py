#!/usr/bin/env python3
"""Keep the current campaign goal visible through each gameplay phase."""

from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HUD = (ROOT / "scripts" / "hud.gd").read_text(encoding="utf-8")
MAIN = (ROOT / "scripts" / "main.gd").read_text(encoding="utf-8")


def body(source: str, name: str) -> str:
    match = re.search(rf"^func {re.escape(name)}\(.*?(?=^func |\Z)", source, re.M | re.S)
    return match.group(0) if match else ""


def main() -> int:
    failures: list[str] = []
    if "func set_objective(text: String)" not in HUD:
        failures.append("HUD has no persistent objective API")
    if "func _build_objective()" not in HUD:
        failures.append("HUD does not construct the objective marker")
    objective_builder = body(HUD, "_build_objective")
    if "Vector2(346, 108)" not in objective_builder or "Vector2(460, 32)" not in objective_builder:
        failures.append("objective marker is not placed in the safe upper-center area")

    expected = {
        "start_run": "Reach the first arena",
        "_on_wave_started": "Defeat the hounds",
        "_on_wave_cleared": "Travel to the next arena",
        "_on_all_waves_cleared": "Exit through the open gate",
        "_summon_lord": "Defeat the Lord",
        "_on_lord_defeated": "Exit through the open gate",
        "_retry_boss_checkpoint": "Reach the lit gate",
    }
    for function, text in expected.items():
        if f'hud.set_objective("{text}")' not in body(MAIN, function):
            failures.append(f"{function} does not set the objective '{text}'")
    if 'hud.set_objective("")' not in body(MAIN, "_on_portal_entered"):
        failures.append("entering the portal does not clear the objective")
    if 'hud.set_objective("")' not in body(MAIN, "_on_player_died"):
        failures.append("death does not clear the active objective")

    if failures:
        for failure in failures:
            print(f"FAIL check_objective_flow: {failure}")
        return 1
    print("check_objective_flow: every campaign phase keeps the player's next action visible")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
