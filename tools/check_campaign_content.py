#!/usr/bin/env python3
"""Static checks for editor-authored campaign and visual-novel resources."""
from __future__ import annotations
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data" / "campaign"


def main() -> int:
    problems: list[str] = []
    world_files = sorted((DATA / "worlds").glob("*.tres"))
    stage_files = sorted((DATA / "stages").glob("*.tres"))
    biome_files = sorted((DATA / "biomes").glob("*.tres"))
    if len(world_files) != 5:
        problems.append(f"campaign has {len(world_files)} world resources; expected 5")
    if len(stage_files) != 25:
        problems.append(f"campaign has {len(stage_files)} stage resources; expected 25")
    if len(biome_files) != 5:
        problems.append(f"campaign has {len(biome_files)} biome resources; expected 5")
    campaign_path = DATA / "campaign.tres"
    if not campaign_path.is_file():
        problems.append("campaign.tres registry is missing")
    else:
        campaign_source = campaign_path.read_text(encoding="utf-8")
        campaign_worlds = re.findall(r'path="res://data/campaign/worlds/([^\"]+\.tres)"', campaign_source)
        if len(campaign_worlds) != 5:
            problems.append(f"campaign registry references {len(campaign_worlds)} worlds, expected 5")
        for world_name in campaign_worlds:
            if not (DATA / "worlds" / world_name).is_file():
                problems.append(f"campaign references missing world {world_name}")
    all_ids: set[str] = set()
    world_ids: set[str] = set()
    biome_ids: set[str] = set()
    for biome_path in biome_files:
        biome_source = biome_path.read_text(encoding="utf-8")
        biome_id = re.search(r'^id = &"([^\"]+)"', biome_source, re.M)
        if biome_id is None:
            problems.append(f"{biome_path.name} has no biome ID")
        elif biome_id.group(1) in biome_ids:
            problems.append(f"duplicate biome ID: {biome_id.group(1)}")
        else:
            biome_ids.add(biome_id.group(1))
        hazards = re.search(r'^hazard_ids = Array\[StringName\]\(\[(.*?)\]\)', biome_source, re.M)
        if hazards is None or not hazards.group(1).strip():
            problems.append(f"{biome_path.name} has no biome hazard tags")
    for world_path in world_files:
        world = world_path.read_text(encoding="utf-8")
        world_id = re.search(r'^id = &"([^\"]+)"', world, re.M)
        refs = re.findall(r'path="res://data/campaign/stages/([^\"]+\.tres)"', world)
        if world_id is None:
            problems.append(f"{world_path.name} has no stable world ID")
        if len(refs) != 5:
            problems.append(f"{world_path.name} references {len(refs)} stages, expected 5")
        for index, ref in enumerate(refs):
            target = DATA / "stages" / ref
            if not target.is_file():
                problems.append(f"{world_path.name} references missing stage {ref}")
                continue
            stage = target.read_text(encoding="utf-8")
            stage_id = re.search(r'^id = &"([^\"]+)"', stage, re.M)
            boss = re.search(r'^boss_stage = (true|false)', stage, re.M)
            if stage_id is None:
                problems.append(f"{ref} has no stable stage ID")
            else:
                if stage_id.group(1) in all_ids:
                    problems.append(f"duplicate stage ID: {stage_id.group(1)}")
                all_ids.add(stage_id.group(1))
            expected_boss = index == 4
            if boss is None or (boss.group(1) == "true") != expected_boss:
                problems.append(f"{ref} has incorrect boss-stage ordering")
    cutscenes = sorted((DATA / "cutscenes").glob("*.tres"))
    if not cutscenes:
        problems.append("campaign has no authored cutscene resource")
    for cutscene in cutscenes:
        source = cutscene.read_text(encoding="utf-8")
        if not re.search(r'^id = &"[^\"]+"', source, re.M):
            problems.append(f"{cutscene.name} has no ID")
        if not re.search(r'^beats = ', source, re.M):
            problems.append(f"{cutscene.name} has no beats array")
    for resource in DATA.rglob("*.tres"):
        for asset_path in re.findall(r'path="res://([^\"]+)"', resource.read_text(encoding="utf-8")):
            if not (ROOT / asset_path).is_file():
                problems.append(f"{resource.relative_to(ROOT)} references missing res://{asset_path}")
    if problems:
        for problem in problems:
            print("FAIL " + problem)
        return 1
    print(f"check_campaign_content: 5 worlds, 25 stages (4 + boss each), {len(cutscenes)} cutscene(s)")
    print("NOTE: stages are editor-authored content slots; gameplay scenes must be assigned before they can launch")
    return 0


if __name__ == "__main__":
    sys.exit(main())
