#!/usr/bin/env python3
"""Guard the first persistent ARPG loop: earn XP, level, and carry growth forward."""

from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STATE = (ROOT / "scripts" / "campaign_state.gd").read_text(encoding="utf-8")
MAIN = (ROOT / "scripts" / "main.gd").read_text(encoding="utf-8")
HUD = (ROOT / "scripts" / "hud.gd").read_text(encoding="utf-8")
PICKUP = (ROOT / "scripts" / "pickup.gd").read_text(encoding="utf-8")
PLAYER = (ROOT / "scripts" / "player.gd").read_text(encoding="utf-8")
ENEMY = (ROOT / "scripts" / "enemy.gd").read_text(encoding="utf-8")
GEAR = (ROOT / "scripts" / "gear_definition.gd").read_text(encoding="utf-8")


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
    for attribute in ("might", "vitality", "agility"):
        if attribute not in STATE or f'"{attribute}"' not in STATE:
            failures.append(f"persistent {attribute} attribute is missing")
    if "func spend_attribute_point(attribute: StringName) -> bool:" not in STATE:
        failures.append("level-up points cannot be allocated to a character build")
    if "unspent_attribute_points += gained" not in function(STATE, "award_hero_xp"):
        failures.append("level-ups do not grant allocatable attribute points")
    if "func hero_attack_bonus()" not in STATE or "func hero_health_bonus()" not in STATE or "func hero_dash_bonus()" not in STATE:
        failures.append("attributes do not affect attack, health, and dash capacity")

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
    if "CampaignState.hero_health_bonus()" not in function(MAIN, "_apply_hero_progression") or "player._set_max_hp(" not in function(MAIN, "_apply_hero_progression"):
        failures.append("persistent health growth is not applied to the player")
    if "func _set_max_hp(value: int) -> void:" not in PLAYER or "health_changed.emit(current_hp, max_hp)" not in function(PLAYER, "_set_max_hp"):
        failures.append("maximum-heart changes do not preserve and refresh current health")
    if "CampaignState.hero_dash_bonus()" not in function(MAIN, "_apply_hero_progression"):
        failures.append("persistent agility is not applied to dash charges")
    start_run = function(MAIN, "start_run")
    if "CampaignState.unspent_attribute_points > 0" not in start_run or "test_stage == null" not in start_run:
        failures.append("unspent points are not allocated before campaign runs")
    if "hud.attribute_chosen.connect(_on_attribute_chosen)" not in MAIN:
        failures.append("the HUD's build-choice signal is not connected")
    if "func show_attribute_choices(" not in HUD or "func hide_attribute_choices()" not in HUD:
        failures.append("the player has no stat-allocation UI")
    if "func set_character_progress(level: int, xp: int, next_level_xp: int, points: int = 0)" not in HUD:
        failures.append("the player has no visible level/XP progress bar")
    gear_files = list((ROOT / "data" / "gear").glob("*.tres"))
    catalog_links = re.findall(r'res://data/gear/[^" ]+\.tres', MAIN)
    if len(gear_files) < 9 or len(catalog_links) != len(gear_files) or "class_name GearDefinition" not in GEAR:
        failures.append("the campaign has no complete editor-authored equipment catalog")
    if "func acquire_gear(gear: GearDefinition) -> bool:" not in STATE:
        failures.append("gear cannot be discovered, saved, or equipped by slot")
    if "func equip_gear(gear: GearDefinition) -> bool:" not in STATE:
        failures.append("the player cannot manually equip owned gear")
    if "gear_equip_requested" not in HUD or "_on_gear_equip_requested" not in MAIN:
        failures.append("the reliquary has no functional equipment selection")
    if "_character_sheet_selected_slot" not in HUD or '"slot": slot' not in MAIN:
        failures.append("owned gear is not organized by equipment slot")
    if '"rarity": item.rarity' not in MAIN or '"power": item.power' not in MAIN:
        failures.append("the character sheet inventory omits gear rarity or power")
    if "func _gear_comparison(gear: GearDefinition) -> String:" not in MAIN or '"comparison": _gear_comparison(item)' not in MAIN:
        failures.append("gear is not compared with the equipped item in its slot")
    if 'item.get("comparison", "")' not in HUD or "Compared with equipped:" not in HUD:
        failures.append("the reliquary does not show per-stat replacement comparisons")
    if "enum Kind { SOUL, HEART, GEAR }" not in PICKUP or "@export var gear: GearDefinition" not in PICKUP:
        failures.append("gear has no collectible pickup representation")
    if "elif kind == Kind.HEART:" not in PICKUP or '"GearCollectBurst"' not in PICKUP:
        failures.append("gear pickups inherit the heart relic visuals or collection effect")
    if "_spawn_gear_pickup(_hound.global_position)" not in kills:
        failures.append("hounds never drop equipment")
    if "func _gear_drop_weight(item: GearDefinition, boss_drop: bool) -> int:" not in MAIN or "72" not in function(MAIN, "_gear_drop_weight"):
        failures.append("gear rarity is not weighted across common, rare, and legendary drops")
    if "rarity_names" not in PICKUP or "gear.bonus_summary()" not in PICKUP:
        failures.append("dropped gear does not show its rarity and stat bonuses")
    if "_equipped_weapon_gear()" not in PLAYER or "hound.apply_slow(" not in PLAYER:
        failures.append("weapon effects are not applied to living hounds on hit")
    if "func apply_slow(duration: float, factor: float) -> void:" not in ENEMY or "_slow_factor" not in ENEMY:
        failures.append("the enemy has no timed slow effect for weapon affixes")
    if "func _tick_dash_charge(delta: float) -> void:" not in PLAYER or "WINDSTEP_GEAR.dash_recharge_bonus" not in PLAYER:
        failures.append("equipped boots cannot modify dash recovery speed")
    if "_spawn_gear_pickup(_lord.global_position, true)" not in function(MAIN, "_on_lord_defeated"):
        failures.append("bosses do not guarantee rare equipment")
    if "func _character_sheet_summary()" not in MAIN or "Character & Equipment" not in HUD:
        failures.append("the character sheet does not expose equipment and attributes")
    summary = function(MAIN, "_character_sheet_summary")
    if "Sword %d dmg" not in summary or "%d max hearts" not in summary or "%d dash charges" not in summary:
        failures.append("the character sheet does not summarize effective combat stats")

    if failures:
        for failure in failures:
            print(f"FAIL check_arpg_progression: {failure}")
        return 1
    print("check_arpg_progression: campaign XP, persistent levels, stat growth, and HUD progress are wired")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
