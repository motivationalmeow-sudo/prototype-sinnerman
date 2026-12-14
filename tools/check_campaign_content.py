#!/usr/bin/env python3
"""Static checks for editor-authored campaign and visual-novel resources."""
from __future__ import annotations
import json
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
    biome_ids: set[str] = set()
    broken_march_scenes: set[str] = set()
    broken_march_hazard_counts: list[int] = []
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
    assigned_scenes = 0
    for stage_path in stage_files:
        if re.search(r'^scene = ExtResource', stage_path.read_text(encoding="utf-8"), re.M):
            assigned_scenes += 1
    world_scene_paths: dict[str, set[str]] = {}
    regional_dressing = {
        "the_pale_frost": ("show_ambient_motes = true", "show_landmark_story_details = true"),
        "the_ashen_waste": ("show_ground_scatter = true", "show_facade_accents = true"),
        "the_verdant_ruin": ("show_ground_scatter = true", "show_roadside_offerings = true", "show_side_props = true"),
        "the_starless_deep": ("show_ambient_motes = true", "show_weather_and_fog = true", "show_landmark_story_details = true"),
    }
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
            if not re.search(r'^outro_cutscene = ExtResource', stage, re.M):
                problems.append(f"{ref} has no story outro before the next stage")
            if world_path.stem in {
                    "the_pale_frost", "the_ashen_waste",
                    "the_verdant_ruin", "the_starless_deep"} and index == 0:
                if not re.search(r'^intro_cutscene = ExtResource', stage, re.M):
                    problems.append(f"{ref} has no world-arrival intro cutscene")
            if world_path.stem == "the_broken_march":
                scene_match = re.search(r'path="res://scenes/([^\"]+\.tscn)"', stage)
                if scene_match is None:
                    problems.append(f"first-world stage {ref} has no playable Level scene")
                else:
                    scene_path = scene_match.group(1)
                    broken_march_scenes.add(scene_path)
                    level_scene = ROOT / "scenes" / scene_path
                    if not level_scene.is_file():
                        problems.append(f"first-world stage scene is missing: {scene_path}")
                    elif scene_path.startswith("levels/"):
                        level_source = level_scene.read_text(encoding="utf-8")
                        if "region_palette = Array[Color]" in level_source:
                            problems.append(f"{scene_path} uses the parser-fragile typed palette array")
                        profile = re.search(r'arena_hazard_positions = Array\[Vector2\]\(\[(.*?)\]\)', level_source)
                        if profile is None or not profile.group(1).strip():
                            problems.append(f"{scene_path} has no editor-authored hazard profile")
                        else:
                            broken_march_hazard_counts.append(len(re.findall(r'Vector2\(', profile.group(1))))
                    else:
                        broken_march_hazard_counts.append(1)
            else:
                scene_match = re.search(r'path="res://scenes/([^\"]+\.tscn)"', stage)
                if scene_match is None:
                    problems.append(f"{ref} has no playable Level scene")
                else:
                    scene_path = scene_match.group(1)
                    world_scene_paths.setdefault(world_path.stem, set()).add(scene_path)
                    level_scene = ROOT / "scenes" / scene_path
                    if not level_scene.is_file():
                        problems.append(f"stage scene is missing: {scene_path}")
                    elif not scene_path.startswith("levels/"):
                        problems.append(f"{ref} should use an authored level variant scene")
                    else:
                        scene_source = level_scene.read_text(encoding="utf-8")
                        if "region_palette = Array[Color]" in scene_source:
                            problems.append(f"{scene_path} uses the parser-fragile typed palette array")
                        profile = re.search(
                            r'arena_hazard_positions = Array\[Vector2\]\(\[(.*?)\]\)',
                            scene_source)
                        expected_counts = [1, 2, 2, 3, 3]
                        actual_count = len(re.findall(r'Vector2\(', profile.group(1))) \
                            if profile is not None else 0
                        if actual_count != expected_counts[index]:
                            problems.append(
                                f"{scene_path} has {actual_count} hazards; "
                                f"expected {expected_counts[index]} for stage {index + 1}")
                        rgba = []
                        for zone in range(4):
                            color = re.search(
                                rf'^region_color_zone{zone} = Color\(([^()]*)\)$',
                                scene_source, re.M)
                            if color is not None:
                                rgba.append(color.group(1))
                        if len(rgba) != 4 or any(len(color.split(",")) != 4 for color in rgba):
                            problems.append(f"{scene_path} needs four scalar RGBA zone colors")
                        for dressing in regional_dressing.get(world_path.stem, ()):
                            if dressing not in scene_source:
                                problems.append(f"{scene_path} is missing regional dressing: {dressing}")
                if not re.search(r'^biome = ExtResource', stage, re.M):
                    problems.append(f"{ref} has no biome assignment")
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
    if len(broken_march_scenes) != 5:
        problems.append(f"first world has {len(broken_march_scenes)} distinct playable stage scenes; expected 5")
    if broken_march_hazard_counts != [1, 2, 2, 3, 3]:
        problems.append(f"first-world hazard escalation is {broken_march_hazard_counts}; expected [1, 2, 2, 3, 3]")
    for world_name, scene_paths in world_scene_paths.items():
        if len(scene_paths) != 5:
            problems.append(f"{world_name} has {len(scene_paths)} distinct playable scenes; expected 5")
    if assigned_scenes != 25:
        problems.append(f"campaign has {assigned_scenes}/25 playable stage scenes")
    route_profiles: dict[int, str] = {}
    for scene_path in (ROOT / "scenes" / "levels").glob("*.tscn"):
        scene_source = scene_path.read_text(encoding="utf-8")
        profile_match = re.search(r"^route_profile = (\d+)$", scene_source, re.M)
        if profile_match is None:
            problems.append(f"{scene_path.name} has no distinctive route profile")
            continue
        profile = int(profile_match.group(1))
        if profile in route_profiles:
            problems.append(f"{scene_path.name} duplicates route profile {profile} from {route_profiles[profile]}")
        route_profiles[profile] = scene_path.name
    expected_route_profiles = set(range(0, 25))
    if set(route_profiles) != expected_route_profiles:
        problems.append(f"stage route profiles are {sorted(route_profiles)}; expected unique profiles 0..24")
    route_layouts: set[str] = set()
    for scene_path in sorted((ROOT / "scenes" / "levels").glob("level*.tscn")):
        scene_source = scene_path.read_text(encoding="utf-8")
        layout_match = re.search(r'^route_layout_json = "(.*)"$', scene_source, re.M)
        if layout_match is None:
            problems.append(f"{scene_path.name} has no bespoke platform layout data")
            continue
        try:
            layout = json.loads(json.loads('"' + layout_match.group(1) + '"'))
        except (json.JSONDecodeError, TypeError):
            problems.append(f"{scene_path.name} has invalid route layout JSON")
            continue
        if not isinstance(layout, list) or len(layout) < 20:
            problems.append(f"{scene_path.name} has too few authored platforms")
            continue
        try:
            platforms = sorted(
                [(float(p[0]), float(p[1]), float(p[2])) for p in layout],
                key=lambda p: p[0])
        except (TypeError, ValueError, IndexError):
            problems.append(f"{scene_path.name} has malformed platform descriptors")
            continue
        if platforms[0][0] - platforms[0][2] * 0.5 > 1.2:
            problems.append(f"{scene_path.name} platform path starts beyond player spawn")
        if platforms[-1][0] + platforms[-1][2] * 0.5 < 167.0:
            problems.append(f"{scene_path.name} platform path ends before the portal")
        for left, right in zip(platforms, platforms[1:]):
            gap = right[0] - right[2] * 0.5 - (left[0] + left[2] * 0.5)
            if gap > 0.02 and abs(right[1] - left[1]) / gap > 0.53:
                problems.append(f"{scene_path.name} causeway ramp exceeds the walkable profile")
        signature = json.dumps(platforms, separators=(",", ":"))
        if signature in route_layouts:
            problems.append(f"{scene_path.name} duplicates another stage's full platform layout")
        route_layouts.add(signature)
    if len(route_layouts) != 25:
        problems.append(f"campaign has {len(route_layouts)}/25 unique authored platform layouts")
    main_source = (ROOT / "scripts" / "main.gd").read_text(encoding="utf-8")
    level_source = (ROOT / "scripts" / "level.gd").read_text(encoding="utf-8")
    map_source = (ROOT / "scripts" / "campaign_map.gd").read_text(encoding="utf-8")
    runtime_links = {
        "campaign map stage selection is connected": "campaign_map.stage_selected.connect(_on_campaign_stage_selected)" in main_source,
        "selected stage Level scenes are swapped into the run host": "stage.scene.instantiate() as Level" in main_source,
        "regular stages open the exit while boss stages hold the Lord": "not campaign_stage.boss_stage" in main_source and "portal.open_portal()" in main_source and "portal.set_lit()" in main_source,
        "level variants build their Inspector-authored hazard positions": "arena_hazard_positions" in level_source and "for index in arena_hazard_positions.size()" in level_source,
        "world-specific signature mechanics are built": "func _build_world_mechanics()" in level_source and "REGIONAL_HAZARD_SCRIPT" in level_source and (ROOT / "scripts" / "regional_hazard.gd").is_file(),
        "stage clear awards persistent progress": "CampaignState.complete_stage(campaign_stage.id" in main_source,
        "stage outro cutscenes are played": "cutscene_player.play_sequence(campaign_stage.outro_cutscene)" in main_source,
        "stage intros play before the run": "campaign_stage.intro_cutscene" in main_source,
        "completed chapters auto-advance": "campaign_map.next_stage_after(campaign_stage)" in main_source and "_advance_campaign_stage" in main_source,
        "campaign map can find the next chapter": "func next_stage_after(stage: CampaignStage) -> CampaignStage:" in map_source,
        "completed stages cannot be replayed from the map": "button.disabled = completed or not unlocked or stage.scene == null" in map_source and "not CampaignState.is_stage_complete(stage.id)" in map_source,
        "boss outro does not loop": re.search(
            r"not\s+_campaign_outro_playing\s+and\s+not\s+_campaign_outro_finished",
            main_source,
        ) is not None,
        "cross-world map returns the game to a selectable state": re.search(
            r"func _advance_campaign_stage\([\s\S]*?state = State\.MENU[\s\S]*?campaign_map\.open_map_for_stage",
            main_source,
        ) is not None,
        "selected chapters return to the menu state before their intro": re.search(
            r"func _on_campaign_stage_selected\([\s\S]*?state = State\.MENU[\s\S]*?_install_campaign_stage",
            main_source,
        ) is not None,
    }
    for label, passed in runtime_links.items():
        if not passed:
            problems.append(label)
    cutscenes = sorted((DATA / "cutscenes").glob("*.tres"))
    if len(cutscenes) < 30:
        problems.append(f"campaign has {len(cutscenes)} cutscenes; story sequence needs at least 30")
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
    playable_broken_march = sum(1 for scene in broken_march_scenes if (ROOT / "scenes" / scene).is_file())
    print(f"check_campaign_content: 5 worlds, 25/25 playable stages, 25 unique platform layouts; Broken March has {playable_broken_march}/5 scenes, hazards {broken_march_hazard_counts}, and {len(cutscenes)} cutscenes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
