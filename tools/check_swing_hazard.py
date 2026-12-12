#!/usr/bin/env python3
"""Keep the swinging reliquary's timing cue subtle, configurable, and accessible."""
from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = (ROOT / "scripts" / "swing_hazard.gd").read_text()
LEVEL = (ROOT / "scripts" / "level.gd").read_text()
MAIN = (ROOT / "scripts" / "main.gd").read_text()

checks = {
    "Inspector intensity control": r"@export_range\(0\.0, 1\.0, 0\.05\) var telegraph_intensity: float = 0\.6",
    "biome color control": r"@export var reliquary_tint: Color = Color\(0\.27, 0\.21, 0\.14, 1\.0\)",
    "phase-based approach cue": r"var approach := clampf\(1\.0 - absf\(sin\(phase\)\) \* 2\.2, 0\.0, 1\.0\)",
    "cue intensity applied to pulse": r"var pulse := approach \* telegraph_intensity",
    "reduced-glow accessibility path": r"0\.08 if HUD\.reduced_glow else 0\.12 \+ pulse \* 0\.5",
}
for label, pattern in checks.items():
    if re.search(pattern, SOURCE) is None:
        raise SystemExit(f"check_swing_hazard: FAIL — missing {label}")
if re.search(r"hazard\.reliquary_tint = _region_color\(hazard_zone, 0\.12\)", LEVEL) is None:
    raise SystemExit("check_swing_hazard: FAIL — relic tint must follow the regional palette")
if "@export var arena_hazard_positions: Array[Vector2] = [Vector2(43.0, 1.05)]" not in LEVEL:
    raise SystemExit("check_swing_hazard: FAIL — teach the first sweep in arena one")
if "func _current_arena_has_reliquary() -> bool:" not in MAIN or "_current_arena_has_reliquary():" not in MAIN:
    raise SystemExit("check_swing_hazard: FAIL — the wave hint must follow actual arena hazard placement")

print("check_swing_hazard: first-arena introduction, adaptive hint, readable cue, and reduced-glow path OK")
