#!/usr/bin/env python3
"""Guard the first persistent ARPG loop: earn XP, level, and carry growth forward."""

from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STATE = (ROOT / "scripts" / "campaign_state.gd").read_text(encoding="utf-8")
MAIN = (ROOT / "scripts" / "main.gd").read_text(encoding="utf-8")
HUD = (ROOT / "scripts" / "hud.gd").read_text(encoding="utf-8")


def function(source: str, name: str) -> str:
    match = re.search(rf"^func {re.escape(name)}\(.*?(?=^func |\Z)", source, re.M | re.S)
    return match.group(0) if match else ""


def main() -> int:
    failures: list[str] = []
    for field in ("hero_level", "hero_xp"):
        if field not in STATE or f'"{field.replace("hero_", "")}"' not in STATE:
            failures.append(f"persistent character {field} is missing from save/load")
    if "func award_hero_xp(amount: int) -> int:" not in STATE:
        failures.append("CampaignState has no XP award/level-up path")
    if "HERO_LEVEL_CAP" not in STATE or "xp_for_next_level()" not in STATE:
        failures.append("character progression has no cap or escalating XP thresholds")
    if "func hero_attack_bonus()" not in STATE or "func hero_health_bonus()" not in STATE:
        failures.append("character levels do not grow combat and survivability stats")

    kills = function(MAIN, "_on_hound_killed")
    if "if test_stage == null:" not in kills or "award_hero_xp(15)" not in kills:
        failures.append("campaign kills do not award XP safely outside test mode")
    if "hud.set_character_progress" not in function(MAIN, "_apply_hero_progression"):
        failures.append("the HUD is not updated when character XP or level changes")
    finish = function(MAIN, "_finish_ending")
    if "award_hero_xp(stage_xp)" not in finish or "125 if campaign_stage.boss_stage else 45" not in finish:
        failures.append("regular/boss stage completion XP rewards are missing")
    if "CampaignState.hero_attack_bonus()" not in function(MAIN, "_apply_hero_progression"):
        failures.append("persistent attack growth is not applied to the player")
    if "CampaignState.hero_health_bonus()" not in function(MAIN, "_apply_hero_progression"):
        failures.append("persistent health growth is not applied to the player")
    if "func set_character_progress(level: int, xp: int, next_level_xp: int)" not in HUD:
        failures.append("the player has no visible level/XP progress bar")

    if failures:
        for failure in failures:
            print(f"FAIL check_arpg_progression: {failure}")
        return 1
    print("check_arpg_progression: campaign XP, persistent levels, stat growth, and HUD progress are wired")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
