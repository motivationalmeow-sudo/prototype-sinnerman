#!/usr/bin/env python3
"""Guard the deliberate, low-clutter default for the Broken March dressing.

The optional detail remains authorable in Godot; this gate only ensures it
stays opt-in and that the scene's deliberate anchor silhouettes stay visible.
Run with: python3 tools/check_visual_dressing.py
"""
from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LEVEL_GD = (ROOT / "scripts" / "level.gd").read_text()
SCENE = (ROOT / "scenes" / "level.tscn").read_text()
BACKDROP_GD = (ROOT / "scripts" / "parallax_backdrop.gd").read_text()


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

# These are the few hand-placed accents/landmarks retained in the composition.
retained = {"Shard0", "Shard5", "Shard9", "Stone2", "ArchL", "ArchR", "ArchT"}
hidden = {
    "Shard1", "Shard2", "Shard3", "Shard4", "Shard6", "Shard7", "Shard8",
    "Shard10", "Shard11", "Lean0", "Lean1", "Lean2", "Stone0", "Stone1",
    "Stone3", "Stone4", "ArchS", "ArchS2", "Tower0", "Tower1", "Tower2",
    "Tower3", "Tower4", "Tower5", *(f"Mote{i:02d}" for i in range(8)),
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
if "var towers: Array[float] = [8.0, 29.0, 53.0, 77.0, 101.0, 125.0, 151.0]" not in BACKDROP_GD:
    fail("distant ruin landmarks changed; review skyline spacing deliberately")

print("check_visual_dressing: opt-in detail, sparse skyline, and anchor visibility OK")
