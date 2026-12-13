#!/usr/bin/env python3
"""Validate the editor-selectable, non-persistent campaign stage test runner."""

from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAIN = (ROOT / "scripts" / "main.gd").read_text(encoding="utf-8")
PLAYER = (ROOT / "scripts" / "player.gd").read_text(encoding="utf-8")


def body(name: str) -> str:
    match = re.search(rf"^func {re.escape(name)}\(.*?(?=^func |\Z)", MAIN, re.M | re.S)
    return match.group(0) if match else ""


def main() -> int:
    failures: list[str] = []
    if "@export var test_stage: CampaignStage" not in MAIN:
        failures.append("Main has no CampaignStage selector for the Godot Inspector")
    ready = body("_ready")
    if "if test_stage != null:" not in ready or "_install_campaign_stage(test_stage)" not in ready:
        failures.append("assigned test stages are not installed at launch")
    if 'call_deferred("_start_test_stage")' not in ready:
        failures.append("the selected test stage is not launched after ready")
    start_test = body("_start_test_stage")
    if "start_run()" not in start_test:
        failures.append("test mode does not begin the selected stage")

    start_run = body("start_run")
    if "@export var test_invincible: bool = false" not in MAIN:
        failures.append("Main has no opt-in invincibility checkbox for test runs")
    if "player.set_test_invincible(test_stage != null and test_invincible)" not in start_run:
        failures.append("test invincibility is not restricted to direct test-stage runs")
    damage_match = re.search(r"^func take_damage\(.*?(?=^func |\Z)", PLAYER, re.M | re.S)
    damage = damage_match.group(0) if damage_match else ""
    if "_test_invincible" not in damage or "func set_test_invincible(enabled: bool)" not in PLAYER:
        failures.append("the player damage path ignores the test invincibility switch")
    if "campaign_stage != null and test_stage == null" not in start_run:
        failures.append("test runs overwrite the campaign resume stage")
    ending = body("_finish_ending")
    if "if test_stage != null:" not in ending or "hud.show_win_panel(_pending_win_stats, true)" not in ending:
        failures.append("test runs do not end on a replayable results panel")
    elif "CampaignState.complete_stage" in ending[:ending.find("if (", ending.find("if test_stage != null:"))]:
        failures.append("test runs can still mark campaign stages complete")
    if "if test_stage == null:" not in start_run or "_runs_played += 1" not in start_run:
        failures.append("test runs are still counted as campaign attempts")
    for function in ("_on_player_died", "_on_portal_entered"):
        if "if test_stage == null:" not in body(function):
            failures.append(f"{function} can still write campaign best-run records in test mode")

    stages = list((ROOT / "data" / "campaign" / "stages").glob("*.tres"))
    if len(stages) != 25:
        failures.append(f"expected 25 selectable stage resources; found {len(stages)}")

    if failures:
        for failure in failures:
            print(f"FAIL check_stage_test_runner: {failure}")
        return 1
    print("check_stage_test_runner: all 25 campaign stages can launch directly without progression writes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
