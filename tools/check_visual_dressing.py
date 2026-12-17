#!/usr/bin/env python3
"""Guard the deliberate, low-clutter default for the Broken March dressing.

The optional detail remains authorable in Godot; this gate only ensures it
stays opt-in and that the scene's deliberate anchor silhouettes stay visible.
Run with: python3 tools/check_visual_dressing.py
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LEVEL_GD = (ROOT / "scripts" / "level.gd").read_text()
SCENE = (ROOT / "scenes" / "level.tscn").read_text()
BLOCK_SCENE = (ROOT / "scenes" / "block.tscn").read_text()
BACKDROP_GD = (ROOT / "scripts" / "parallax_backdrop.gd").read_text()
sys.path.insert(0, str(ROOT / "tools"))
import level_scene  # noqa: E402


def fail(message: str) -> None:
    raise SystemExit(f"check_visual_dressing: FAIL — {message}")


optional_layers = (
    "show_ground_scatter",
    "show_roadside_offerings",
    "show_ambient_motes",
    "show_weather_and_fog",
    "show_side_props",
    "show_facade_accents",
    "show_landmark_story_details",
)
for property_name in optional_layers:
    if not re.search(rf"@export var {property_name}: bool = false\b", LEVEL_GD):
        fail(f"{property_name} must stay an Inspector-editable, opt-in layer")
if not re.search(r"@export_range\(3\.0, 12\.0, 0\.1\) var facade_joint_spacing: float = 5\.2", LEVEL_GD):
    fail("masonry joint spacing must remain safely adjustable in the Inspector")
if not re.search(r"@export var show_start_threshold: bool = true", LEVEL_GD):
    fail("the opening threshold must be on by default and Inspector-editable")
for zone in range(4):
    if not re.search(rf"@export var region_color_zone{zone}: Color = Color\(", LEVEL_GD):
        fail("the shared four-zone palette must use editable scalar Color properties")
if "stone_road_soft.png" not in BLOCK_SCENE:
    fail("the corridor should use the softened road-stone texture")
if not (ROOT / "assets" / "placeholders" / "textures" / "stone_road_soft.png").is_file():
    fail("the softened road-stone texture asset is missing")
if LEVEL_GD.count("_region_color(") < 8:
    fail("regional dressing should derive hues from the shared palette")
if not re.search(r"if show_start_threshold:\n\s+_build_start_threshold\(\)", LEVEL_GD):
    fail("the opening threshold must be gated by its Inspector toggle")


ready_block = LEVEL_GD.split("func _ready() -> void:", 1)[1].split("\n\n", 1)[0]
layer_calls = {
    "show_ground_scatter": "_build_region_ground_detail()",
    "show_roadside_offerings": "_build_story_remnants()",
    "show_ambient_motes": "_build_ambient_motes()",
    "show_weather_and_fog": "_build_region_weather()",
    "show_side_props": "_build_props()",
}
for property_name, required_call in layer_calls.items():
    if not re.search(rf"if {property_name}:.*\n\s*{re.escape(required_call)}", ready_block):
        fail(f"{required_call} must be gated by {property_name}")
if not re.search(r"if show_landmark_story_details:\n\s+_build_landmark_vignette\(landmark, zone, primary\)", LEVEL_GD):
    fail("landmark story details must be gated by show_landmark_story_details")
if not re.search(r"if show_facade_accents and width > 7\.0:", LEVEL_GD):
    fail("facade accents must be gated by show_facade_accents")

# These are the few hand-placed accents/landmarks retained in the composition.
retained = {"Shard0", "Shard5", "Shard9", "ArchL", "ArchR", "ArchT"}
hidden = {
    "Shard1", "Shard2", "Shard3", "Shard4", "Shard6", "Shard7", "Shard8",
    "Shard10", "Shard11", "Lean0", "Lean1", "Lean2", "Stone0", "Stone1", "Stone2",
    "Stone3", "Stone4", "ArchS", "ArchS2", "Tower0", "Tower1", "Tower2",
    "Tower3", "Tower4", "Tower5", "Mote01", "Mote02", "Mote04", "Mote06",
}


def scene_node_block(name: str) -> str:
    match = re.search(rf'^\[node name="{re.escape(name)}"[^\n]*\]\n(.*?)(?=^\[|\Z)', SCENE, re.M | re.S)
    if match is None:
        fail(f"expected authored node {name} is missing")
    return match.group(1)


for name in retained:
    if re.search(r"^visible = false$", scene_node_block(name), re.M):
        fail(f"anchor {name} should remain visible")
for name in hidden:
    if not re.search(r"^visible = false$", scene_node_block(name), re.M):
        fail(f"clutter node {name} should remain hidden by default")

# Ensure the skyline is sparser than the former twelve-tower picket line.
# Later assigned stages keep the shared route, but carry restrained, authored
# regional palette overrides so their visual emphasis is not identical.
variant_palettes = []
for stage_name, scene_file in (
        ("crossing", "level02.tscn"),
        ("narrowing", "level03.tscn"),
        ("last_road", "level04.tscn"),
        ("bellwarden_arena", "level05.tscn"),
):
    stage_scene = (ROOT / "scenes" / "levels" / scene_file).read_text()
    colors = []
    for zone in range(4):
        color = re.search(
            rf"^region_color_zone{zone} = Color\(([^()]*)\)$",
            stage_scene, re.M)
        if color is None or len(color.group(1).split(",")) != 4:
            fail(f"{stage_name} must define four complete RGBA zone colors")
        colors.append(color.group(1))
    variant_palettes.append(tuple(colors))
if len(set(variant_palettes)) != 4:
    fail("each assigned follow-up stage should have a deliberate palette variant")

if "var towers: Array[float] = [8.0, 29.0, 53.0, 77.0, 101.0, 125.0, 151.0]" not in BACKDROP_GD:
    fail("distant ruin landmarks changed; review skyline spacing deliberately")

# The software composition preview must not resurrect hidden scene decorations.
parsed_shards = {item["name"] for item in level_scene.shard_meshes()}
if parsed_shards & hidden:
    fail(f"preview parser includes hidden shards: {sorted(parsed_shards & hidden)}")
parsed_landmarks = {item["name"] for item in level_scene.landmark_boxes()}
if parsed_landmarks & hidden:
    fail(f"preview parser includes hidden landmarks: {sorted(parsed_landmarks & hidden)}")
visible_motes = level_scene.motes()
if len(visible_motes) != 4:
    fail(f"keep four high atmospheric motes for depth, found {len(visible_motes)}")

print("check_visual_dressing: opt-in detail, sparse skyline, anchors, and preview visibility OK")
