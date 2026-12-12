#!/usr/bin/env python3
"""Guard mouse passthrough on visual-only overlays and hidden full-screen UI."""
from __future__ import annotations
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def function(source: str, name: str) -> str:
    match = re.search(rf"^func {re.escape(name)}\(.*?(?=^func |\Z)", source, re.M | re.S)
    return match.group(0) if match else ""


def main() -> int:
    hud = (ROOT / "scripts" / "hud.gd").read_text(encoding="utf-8")
    campaign = (ROOT / "scripts" / "campaign_map.gd").read_text(encoding="utf-8")
    cutscene = (ROOT / "scripts" / "cutscene_player.gd").read_text(encoding="utf-8")
    scene = (ROOT / "scenes" / "main.tscn").read_text(encoding="utf-8")
    checks = {
        "decorative HUD bottom band passes pointer input": (
            "bar.mouse_filter = Control.MOUSE_FILTER_IGNORE" in function(hud, "_build_bottom_bar")
            and "line.mouse_filter = Control.MOUSE_FILTER_IGNORE" in function(hud, "_build_bottom_bar")
        ),
        "ending shade does not cover result controls": (
            "shade.mouse_filter = Control.MOUSE_FILTER_IGNORE" in function(hud, "_build_ending_panel")
        ),
        "campaign map root is explicitly hidden when closed": (
            "_root.hide()" in function(campaign, "_ready")
            and "_root.show()" in function(campaign, "open_map")
            and "_root.hide()" in function(campaign, "close_map")
        ),
        "cutscene root is explicitly hidden outside playback": (
            "_root.hide()" in function(cutscene, "_ready")
            and "_root.show()" in function(cutscene, "play_sequence")
            and "_root.hide()" in function(cutscene, "_finish")
        ),
        "vignette texture ignores pointer input": 'mouse_filter = 2' in scene,
    }
    failed = False
    for label, passed in checks.items():
        print(("PASS " if passed else "FAIL ") + label)
        failed |= not passed
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
