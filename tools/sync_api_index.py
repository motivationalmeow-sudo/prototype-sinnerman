#!/usr/bin/env python3
"""Regenerate tools/godot_api_<major>_<minor>.json from the engine class reference.

`tools/check_api.py` validates scripts and scenes against a compact offline copy
of the Godot class reference. That copy only covers the classes this project
uses (plus their ancestor chains), which keeps it small enough to commit.

Regenerate it whenever the project moves to a new Godot release:

    git clone --filter=blob:none --sparse --depth 1 \\
        --branch 4.7.2-stable https://github.com/godotengine/godot /tmp/godot
    cd /tmp/godot && git sparse-checkout set doc/classes
    python3 tools/sync_api_index.py --docs /tmp/godot/doc/classes --version 4.7
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def load_checker():
    spec = importlib.util.spec_from_file_location(
        "check_api", ROOT / "tools" / "check_api.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def referenced_classes() -> set[str]:
    """Class names mentioned in this project's scripts and scenes."""
    names: set[str] = set()
    for path in list((ROOT / "scripts").glob("*.gd")):
        text = path.read_text()
        for m in re.finditer(r"extends\s+([A-Za-z_]\w*)", text):
            names.add(m.group(1))
        for m in re.finditer(r"(?:@onready\s+)?var\s+\w+\s*:\s*([A-Z]\w*)", text):
            names.add(m.group(1))
        for m in re.finditer(r"\(\s*([A-Z]\w*)\.new\(\)", text):
            names.add(m.group(1))
        for m in re.finditer(r"as\s+([A-Z]\w*)", text):
            names.add(m.group(1))
        for m in re.finditer(r"([A-Z]\w*)\.(?:[A-Z_0-9]+|[a-z_]\w*)\b", text):
            names.add(m.group(1))
    for path in list((ROOT / "scenes").glob("*.tscn")):
        text = path.read_text()
        names.update(re.findall(r'type="([A-Z]\w*)"', text))
        names.update(re.findall(r'SubResource\("([A-Za-z0-9_]+)"\)', text))
    return {n for n in names if n not in {"Vector2", "Vector3", "Color"}}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--docs", required=True, help="path to godot/doc/classes")
    ap.add_argument("--version", required=True, help="engine minor, e.g. 4.7")
    args = ap.parse_args()

    checker = load_checker()
    classes = checker.load_docs(Path(args.docs))

    wanted: set[str] = set()
    for name in referenced_classes():
        if name not in classes:
            continue
        wanted.update(checker.chain(classes, name))
    # '@GlobalScope' holds the global functions GDScript exposes.
    if "@GlobalScope" in classes:
        wanted.add("@GlobalScope")
    # Component nodes are created from code, e.g. HUD builds Label/ColorRect.
    wanted.update(c for c in classes if c in {
        "Label", "ColorRect", "ProgressBar", "TextureRect", "PanelContainer",
        "VBoxContainer", "Button", "StyleBoxFlat", "FontFile", "Theme",
        "AudioStreamPlayer", "AudioStreamWAV", "QuadMesh", "BoxMesh",
        "PlaneMesh", "CapsuleShape3D", "BoxShape3D", "CylinderShape3D",
        "SphereShape3D", "StandardMaterial3D", "Gradient", "Curve",
        "DirectionalLight3D", "OmniLight3D", "CPUParticles3D", "Sprite3D",
        "Label3D", "MeshInstance3D", "Camera3D", "Environment", "Node3D",
        "Node", "Object", "CanvasItem", "Control", "Resource", "RefCounted",
        "CharacterBody3D", "StaticBody3D", "Area3D", "CollisionShape3D",
        "WorldEnvironment", "CanvasLayer", "Viewport", "Input", "InputMap",
        "Time", "RandomNumberGenerator", "ConfigFile", "ResourceLoader",
        "SceneTree", "Engine", "ProjectSettings", "DisplayServer",
        # Animation is authored in code: AnimationPlayer + Animation resources
        # hold the character strips, so their chains must be in the index.
        "AnimationPlayer", "AnimationMixer", "Animation", "AnimationLibrary",
    })

    index = {}
    for name in sorted(wanted):
        info = classes[name]
        index[name] = {
            "inherit": info["inherit"],
            "methods": sorted(info["methods"]),
            "members": sorted(info["members"]),
            "signals": sorted(info["signals"]),
            "constants": sorted(info["constants"]),
        }

    out = ROOT / "tools" / f"godot_api_{args.version.replace('.', '_')}.json"
    out.write_text(json.dumps(index, indent=0, separators=(",", ":")) + "\n")
    print(f"wrote {out.relative_to(ROOT)}  ({out.stat().st_size // 1024} KB, "
          f"{len(index)} classes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
