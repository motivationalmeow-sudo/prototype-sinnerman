#!/usr/bin/env python3
"""Verify every numbered stage instances its biome's editable landmark scene."""

from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FEATURES = [
    "brokenmarch_features.tscn",
    "palefrost_features.tscn",
    "ashenwaste_features.tscn",
    "verdantruin_features.tscn",
    "starlessdeep_features.tscn",
]


def main() -> int:
    failures: list[str] = []
    for world_index, feature in enumerate(FEATURES):
        path = ROOT / "scenes" / "worlds" / feature
        if not path.is_file():
            failures.append(f"missing world feature scene {path.relative_to(ROOT)}")
            continue
        source = path.read_text(encoding="utf-8")
        landmark_nodes = re.findall(r'^\[node name="Landmark\d{2}" type="Node3D"', source, re.M)
        visual_nodes = re.findall(r'^\[node name="[^"]+" type="MeshInstance3D" parent="Landmark\d{2}"\]', source, re.M)
        if len(landmark_nodes) != 4 or len(visual_nodes) < 12:
            failures.append(f"{feature} must define four visual landmark groups")
        for level_number in range(world_index * 5 + 1, world_index * 5 + 6):
            level_path = ROOT / "scenes" / "levels" / f"level{level_number:02d}.tscn"
            if not level_path.is_file():
                failures.append(f"missing numbered stage scene {level_path.name}")
                continue
            level_source = level_path.read_text(encoding="utf-8")
            if f"res://scenes/worlds/{feature}" not in level_source:
                failures.append(f"{level_path.name} does not instance {feature}")
            if f'[node name="Level{level_number:02d}"' not in level_source:
                failures.append(f"{level_path.name} has the wrong root-node number")
    if failures:
        for failure in failures:
            print(f"FAIL check_world_scenes: {failure}")
        return 1
    print("check_world_scenes: all 25 numbered levels instance the correct editable world feature scene")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
