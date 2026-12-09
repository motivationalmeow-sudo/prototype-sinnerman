#!/usr/bin/env python3
"""Keep the foreground frame at the top and bottom edges, clear of play.

The top stalactites and lower rubble are intentionally in front of the play
plane. This gate projects their actual scene bounds through the gameplay camera
and rejects any piece that drifts into the player/platform band.

    python3 tools/check_foreground_frame.py
"""
from __future__ import annotations

import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
from check_visibility import Camera, pitch_degrees, SCREEN_H  # noqa: E402
from level_scene import foreground_meshes, motes  # noqa: E402


def main() -> int:
    rig = (ROOT / "scripts" / "camera_rig.gd").read_text()
    eye = float(re.search(r"@export var eye_height: float = ([\d.]+)", rig).group(1))
    distance = float(re.search(r"@export var distance: float = ([\d.]+)", rig).group(1))
    fov = float(re.search(r"@export var fov: float = ([\d.]+)", rig).group(1))
    camera = Camera(eye, distance, pitch_degrees(), fov)
    meshes = foreground_meshes()
    if not meshes:
        print("FAIL foreground frame has no authored meshes")
        return 1

    problems: list[str] = []
    upper = lower = 0
    for item in meshes:
        angle = item["rz"]
        ca, sa = math.cos(angle), math.sin(angle)
        projected: list[float] = []
        for dx in (-item["w"] * 0.5, item["w"] * 0.5):
            for dy in (-item["h"] * 0.5, item["h"] * 0.5):
                for dz in (-item["d"] * 0.5, item["d"] * 0.5):
                    world_y = item["y"] + dx * sa + dy * ca
                    projected.append(camera.screen_y(world_y, item["z"] + dz))
        lo, hi = min(projected), max(projected)
        if item["name"].startswith("Upper"):
            upper += 1
            if hi > 150:
                problems.append(
                    f"{item['name']} reaches screen y={hi:.0f}px; upper frame "
                    f"must stay above 150px to keep landmarks visible")
        elif item["name"].startswith("Lower"):
            lower += 1
            if lo < SCREEN_H - 88:
                problems.append(
                    f"{item['name']} begins at screen y={lo:.0f}px; lower frame "
                    f"must stay below y={SCREEN_H - 88}px to clear platforms/boots")
        else:
            problems.append(f"unclassified foreground mesh {item['name']}")

    if upper == 0 or lower == 0:
        problems.append("foreground needs both upper and lower framing pieces")

    ambient = motes()
    for i, mote in enumerate(ambient):
        sy = camera.screen_y(mote["y"], mote["z"])
        half_h = mote["pixel_size"] * 64 * 0.5
        top = camera.screen_y(mote["y"] + half_h, mote["z"])
        bottom = camera.screen_y(mote["y"] - half_h, mote["z"])
        if mote["z"] > -1.5 or not 0.0 <= mote["x"] <= 170.0:
            problems.append(f"mote {i} is too close to the play plane or outside the corridor")
        mote_bottom = max(top, bottom)
        if min(top, bottom) < 60.0 or mote_bottom > 200.0:
            problems.append(f"mote {i} projects to {sy:.0f}px; motes must stay in the upper atmosphere band")
        # Keep a deliberate screen-space buffer between these sky details and
        # the runner/halo, whose highest authored point is below y=300px.
        if 300.0 - mote_bottom < 100.0:
            problems.append(f"mote {i} is too close to the runner/halo screen band")
    if not ambient:
        problems.append("atmosphere has no authored high motes")

    if problems:
        for issue in problems:
            print(f"FAIL {issue}")
        return 1
    print(f"check_foreground_frame: {upper} upper, {lower} lower, and {len(ambient)} "
          f"high-mote pieces stay outside the play band")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
