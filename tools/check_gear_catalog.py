#!/usr/bin/env python3
"""Validate the authored loot catalog and rarity-weighted drop tables."""
from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GEAR_DIR = ROOT / "data" / "gear"
MAIN = (ROOT / "scripts" / "main.gd").read_text(encoding="utf-8")
GEAR_SCRIPT = (ROOT / "scripts" / "gear_definition.gd").read_text(encoding="utf-8")


def main() -> int:
    failures: list[str] = []
    items: list[dict[str, object]] = []
    for path in sorted(GEAR_DIR.glob("*.tres")):
        text = path.read_text(encoding="utf-8")
        fields: dict[str, str] = {}
        for key in ("id", "display_name", "slot", "power", "attack_bonus",
                    "health_bonus", "dash_bonus", "rarity"):
            match = re.search(rf"^{key} = (.+)$", text, re.M)
            if match:
                fields[key] = match.group(1).strip()
        missing = {"id", "display_name", "slot", "power", "attack_bonus",
                   "health_bonus", "dash_bonus", "rarity"} - fields.keys()
        if missing:
            failures.append(f"{path.name}: missing resource fields {sorted(missing)}")
            continue
        gear_id = fields["id"].strip('&"')
        try:
            slot = int(fields["slot"])
            power = int(fields["power"])
            rarity = int(fields["rarity"])
            bonuses = [int(fields[key]) for key in
                       ("attack_bonus", "health_bonus", "dash_bonus")]
        except ValueError:
            failures.append(f"{path.name}: numeric fields must be integers")
            continue
        if not gear_id or path.stem != gear_id:
            failures.append(f"{path.name}: resource filename and stable id must match")
        if slot not in range(3) or rarity not in range(3) or power < 1:
            failures.append(f"{path.name}: invalid slot, rarity, or power")
        if max(bonuses, default=0) <= 0:
            failures.append(f"{path.name}: item has no combat bonus")
        items.append({"id": gear_id, "slot": slot, "rarity": rarity,
                      "power": power, "bonuses": bonuses})

    ids = [str(item["id"]) for item in items]
    if len(ids) != len(set(ids)):
        failures.append("item IDs are not unique")
    for slot in range(3):
        if not any(int(item["slot"]) == slot for item in items):
            failures.append(f"equipment slot {slot} has no catalog item")
    if not {0, 1, 2}.issubset({int(item["rarity"]) for item in items}):
        failures.append("catalog must include common, rare, and legendary drops")
    for item in items:
        if int(item["rarity"]) == 2 and int(item["power"]) < 3:
            failures.append(f"legendary {item['id']} must be at least power 3")

    expected_weights = {
        0: "0: return 0 if boss_drop else 72",
        1: "1: return 25 if boss_drop else 24",
        2: "2: return 8 if boss_drop else 4",
    }
    for rarity, expected in expected_weights.items():
        if expected not in MAIN:
            failures.append(f"rarity {rarity} has an unexpected ordinary/boss drop weight")
    if "1: return 25 if boss_drop else 24" not in MAIN:
        failures.append("rare drop weights differ for ordinary and boss rewards")
    if "2: return 8 if boss_drop else 4" not in MAIN:
        failures.append("legendary drop weights differ for ordinary and boss rewards")
    if "if boss_drop and item.rarity == 0:" not in MAIN:
        failures.append("boss drops must exclude common items")
    if "class_name GearDefinition" not in GEAR_SCRIPT or "func bonus_summary()" not in GEAR_SCRIPT:
        failures.append("gear resources lack the shared definition and stat summary")
    frostfang = (GEAR_DIR / "frost_fang.tres").read_text(encoding="utf-8")
    if "slow_duration = 2.0" not in frostfang or "slow_factor = 0.72" not in frostfang:
        failures.append("Frostfang must carry its authored hound-slowing weapon effect")
    if "slow_duration" not in GEAR_SCRIPT or "slows hounds" not in GEAR_SCRIPT:
        failures.append("the shared gear definition does not expose effect summaries")
    windstep = (GEAR_DIR / "windstep_greaves.tres").read_text(encoding="utf-8")
    if "dash_recharge_bonus = 0.2" not in windstep:
        failures.append("Windstep must carry its authored dash-recharge affix")
    if "dash_recharge_bonus" not in GEAR_SCRIPT or "faster dash recovery" not in GEAR_SCRIPT:
        failures.append("the gear definition does not expose dash recovery affixes")
    if "WINDSTEP_GEAR.dash_recharge_bonus" not in (ROOT / "scripts" / "player.gd").read_text(encoding="utf-8"):
        failures.append("equipped Windstep boots do not accelerate dash recovery")

    if failures:
        for failure in failures:
            print(f"FAIL check_gear_catalog: {failure}")
        return 1
    print(f"check_gear_catalog: {len(items)} valid items across 3 slots; rarity tables are weighted")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
