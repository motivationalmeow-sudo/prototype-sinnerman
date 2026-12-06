#!/usr/bin/env python3
"""The level scene must still describe a completable corridor.

The level used to be const arrays in scripts/level.gd. It is now real nodes in
scenes/level.tscn, which is a better thing to edit but a worse thing to have
silently rot: nothing stops a floor being dragged into a 6 m gap in the editor,
and no engine error would tell you.

This gate reads the scene the way level.gd does and asserts the layout is still
walkable end to end:

  * every floor block has a sane size and is where it says it is;
  * the corridor starts at the spawn and reaches the portal;
  * no gap exceeds the jump reach (check_level proves the arc; this proves the
    jump is there at all);
  * soul and heart markers sit above real floor, not in a gap;
  * checkpoints are on solid ground and include the spawn.

    python3 tools/check_level_scene.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, HERE)

import level_scene  # noqa: E402

ROOT = HERE.parent
MAIN = ROOT / "scripts" / "main.gd"
PLAYER = ROOT / "scripts" / "player.gd"
BLOCK_GD = ROOT / "scripts" / "block.gd"

# From check_jump.py's simulation; a standing jump covers less, so anything
# inside this is jumpable from a run.
RUNNING_REACH = 2.53


def main() -> int:
    problems: list[str] = []
    spans = level_scene.solids()

    if not spans:
        print("  FAIL scenes/level.tscn has no Floor blocks")
        return 1

    # --- 1. every floor is a real block ---------------------------------
    for x0, x1, top in spans:
        if x1 <= x0:
            problems.append(f"floor {x0}..{x1} has no width")
        if x1 - x0 < 0.5:
            problems.append(f"floor {x0}..{x1} is {x1 - x0:.2f} m wide - too "
                            f"small to stand on")

    # --- 2. the corridor spans spawn to portal --------------------------
    first_x = spans[0][0]
    last_x = spans[-1][1]
    if first_x > 1.2:
        problems.append(f"the corridor starts at x {first_x}, but the player "
                        f"spawns at x 1.2 - he would fall")
    if last_x < 167.0:
        problems.append(f"the corridor ends at x {last_x}, but the portal is "
                        f"at x 167 - it would float over a gap")

    # --- 3. no unjumpable gap -------------------------------------------
    for (_a0, a1, a_top), (b0, _b1, b_top) in zip(spans, spans[1:]):
        gap = b0 - a1
        if gap <= 0.0:
            continue
        if gap > RUNNING_REACH:
            problems.append(
                f"gap {a1:.1f}..{b0:.1f} is {gap:.2f} m, past the "
                f"{RUNNING_REACH} m running jump - the run cannot be finished")

    # --- 4. pickups hang over real floor --------------------------------
    for name, marks in (("soul", level_scene.soul_spots()),
                        ("heart", level_scene.heart_spots())):
        for x, y in marks:
            ground = level_scene.ground_height_at(x, spans)
            if abs(y - ground) > 3.0:
                problems.append(
                    f"{name} at x {x:.1f} sits at y {y:.2f} but the floor "
                    f"there is y {ground:.2f} - it would be unreachable")

    if not level_scene.soul_spots():
        problems.append("no soul markers - the run cannot be completed")
    if not level_scene.heart_spots():
        problems.append("no heart markers")

    # --- 5. checkpoints are on ground and cover the spawn ---------------
    marks = level_scene.checkpoints()
    if not marks:
        problems.append("no checkpoints - a fall would have nowhere to respawn")
    else:
        if min(marks) > 1.2:
            problems.append(f"the first checkpoint is at x {min(marks)}, after "
                            f"the spawn at x 1.2")
        for x in marks:
            if not any(x0 <= x <= x1 for x0, x1, _t in spans):
                problems.append(f"checkpoint at x {x} is over a gap - respawning "
                                f"there would drop the player")
        if max(marks) < 120.0:
            problems.append(f"the last checkpoint is at x {max(marks)}; zone 4 "
                            f"(x 126..168) has no respawn behind it")

    # --- 6. shrines sit on the corridor, before the arena they serve -----
    ## The shrine is the only place souls are spent, so its placement IS the
    ## economy's pacing: a shrine the player can only reach after the wave it
    ## would have helped with is a shrine that does nothing.
    for x, y in level_scene.shrines():
        ground = level_scene.ground_height_at(x, spans)
        if not any(x0 <= x <= x1 for x0, x1, _t in spans):
            problems.append(f"shrine at x {x:.1f} is over a gap")
        elif abs(y - ground) > 0.35:
            problems.append(f"shrine at x {x:.1f} sits at y {y:.2f} but the "
                            f"floor there is y {ground:.2f} - it floats or sinks")
        # BOTH altars have to be reachable, not just the shrine's centre. The
        # first placement looked fine and put the amber altar over a gap: the
        # heal could be bought and the sharpen could not.
        for side in (-1.6, 1.6):
            ex = x + side
            if not any(x0 <= ex <= x1 for x0, x1, _t in spans):
                problems.append(f"shrine at x {x:.1f}: the altar at x {ex:.1f} "
                                f"is over a gap - half the choice is missing")
            else:
                ey = level_scene.ground_height_at(ex, spans)
                if abs(ey - ground) > 0.25:
                    problems.append(
                        f"shrine at x {x:.1f}: the altar at x {ex:.1f} stands "
                        f"{ey - ground:+.2f} m off the shrine's step - the two "
                        f"halves of the choice should share a floor")
        for ax, _name in level_scene.arenas():
            if 0.0 < x - ax < 5.0:
                problems.append(f"shrine at x {x:.1f} is {x - ax:.1f} m past "
                                f"the arena at {ax:.0f} - it is only reachable "
                                f"after the fight it was meant to prepare for")
    if len(level_scene.shrines()) < 2:
        problems.append("fewer than two shrines; the heal/sharpen choice needs "
                        "to happen more than once to be a choice")

    problems.extend(check_block_scene())
    problems.extend(check_shared_resources())
    problems.extend(check_no_shapeless_bodies())

    print(f"level scene: {len(spans)} floors, x {first_x:.1f} .. {last_x:.1f}")
    print(f"  {len(level_scene.soul_spots())} soul markers, "
          f"{len(level_scene.heart_spots())} heart markers, "
          f"{len(marks)} checkpoints")
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("OK — the scene describes a complete, jumpable corridor")
    return 0


BLOCK_SCENE = ROOT / "scenes" / "block.tscn"
VALIDATORS = ("Block", "Floor")


def check_block_scene() -> list[str]:
    """The block scene must be solid and visible as nodes, not at runtime.

    It used to be a bare StaticBody3D whose CollisionShape3D and MeshInstance3D
    were created in _ready(). That runs when the game runs - so in the EDITOR
    every floor was shapeless, and Godot warned once per block: "This node has
    no shape, so it can't collide or interact with other objects."
    """
    problems: list[str] = []
    if not BLOCK_SCENE.exists():
        return [f"{BLOCK_SCENE.relative_to(ROOT)} is missing"]
    text = BLOCK_SCENE.read_text()

    if 'type="CollisionShape3D"' not in text:
        problems.append("block.tscn has no CollisionShape3D child - the block "
                        "only becomes solid at runtime, so the editor reports "
                        "it as having no shape")
    if "shape = SubResource(" not in text:
        problems.append("block.tscn's CollisionShape3D has no shape assigned")
    if 'type="MeshInstance3D"' not in text:
        problems.append("block.tscn has no MeshInstance3D child - a visible "
                        "slab built in _ready() cannot be seen or moved in the "
                        "editor")
    if "mesh = SubResource(" not in text:
        problems.append("block.tscn's MeshInstance3D has no mesh assigned")

    # Building geometry in code is exactly the pattern that caused this.
    if BLOCK_GD.exists():
        body = re.sub(r"(?m)(?<!\\)#.*$", "", BLOCK_GD.read_text())
        for ctor, what in (("CollisionShape3D.new()", "collision shape"),
                           ("BoxShape3D.new()", "collision box"),
                           ("MeshInstance3D.new()", "mesh instance"),
                           ("BoxMesh.new()", "box mesh")):
            if ctor in body:
                problems.append(f"block.gd builds its {what} in code "
                                f"({ctor}); it belongs in block.tscn so the "
                                f"editor can see it")
    return problems


def _resolve_parent(nodes: dict[str, dict], parent: str, root: str) -> str:
    """Turn Godot's short `parent="X"` into the node's full path in the tree."""
    if parent in nodes:
        return parent
    matches = [k for k in nodes if k.endswith("/" + parent)]
    if matches:
        # Deepest match wins when several share a name.
        return max(matches, key=len)
    return f"{root}/{parent}" if root else parent


def check_no_shapeless_bodies() -> list[str]:
    """No scene may contain a physics body with no CollisionShape3D child.

    This is the generic form of the block bug: the editor warns, the node still
    exists, and everything looks fine until something needs to collide.

    Godot stores children as their own `[node ... parent="X"]` sections, where
    `parent="."` means "child of the scene root". The tree has to be rebuilt
    from those attributes: a string search for "CollisionShape3D" inside a
    node's own section finds nothing, which is how a first version of this
    check "passed" a scene that had no shapes at all.
    """
    problems: list[str] = []
    bodies = ("StaticBody3D", "RigidBody3D", "CharacterBody3D",
              "AnimatableBody3D", "Area3D")
    for scene in sorted((ROOT / "scenes").glob("*.tscn")):
        nodes: dict[str, dict] = {}
        root: str = ""
        for section in re.split(r"(?m)^\[node ", scene.read_text())[1:]:
            head = section.split("\n")[0]
            m = re.match(r'name="([^"]+)"', head)
            if not m:
                continue
            name = m.group(1)
            t = re.search(r'type="([^"]+)"', head)
            par = re.search(r'parent="([^"]*)"', head)
            if par is None:
                path, root = name, name
            elif par.group(1) == ".":
                path = f"{root}/{name}"
            else:
                # Godot writes the parent as a path relative to the node's own
                # parent chain ("Mend", not "Shrine/Mend"), so the full path is
                # whatever node in the tree that short name resolves to.
                base = _resolve_parent(nodes, par.group(1), root)
                path = f"{base}/{name}"
            nodes[path] = {"type": t.group(1) if t else None,
                           "instance": "instance=ExtResource" in head}

        for path, info in nodes.items():
            if info["type"] not in bodies or info["instance"]:
                continue
            prefix = path + "/"
            has_shape = any(
                other.startswith(prefix) and sub["type"] == "CollisionShape3D"
                for other, sub in nodes.items())
            if not has_shape:
                problems.append(
                    f"{scene.name}: {info['type']} '{path}' has no "
                    f"CollisionShape3D - the editor reports it as shapeless "
                    f"and it cannot collide")
    return problems

def check_shared_resources() -> list[str]:
    """A block that resizes shared resources resizes EVERY block.

    Godot hands every instance of a PackedScene the same sub-resource object
    unless it is marked `resource_local_to_scene`. So when block.gd's `size`
    setter wrote to its BoxShape3D, it was writing to the one shape all 36
    floors held: the level ended up as 36 copies of whichever block loaded last.

    That shipped. Every floor became the rail's 8 m tall wall, the player fell
    through the world on the first step and died with "The hounds got you!" -
    and no static check noticed, because every node and property was valid and
    each block individually looked correct in the editor.
    """
    problems: list[str] = []
    if not BLOCK_SCENE.exists():
        return [f"{BLOCK_SCENE.relative_to(ROOT)} is missing"]
    text = BLOCK_SCENE.read_text()

    # Per-instance geometry/materials must not be shared.
    for m in re.finditer(r'\[sub_resource type="(\w+)" id="([^"]+)"\]\n([^\[]*)',
                         text):
        kind, ident, body = m.group(1), m.group(2), m.group(3)
        if kind not in ("BoxShape3D", "BoxMesh", "StandardMaterial3D",
                        "CapsuleShape3D", "SphereShape3D", "CylinderShape3D"):
            continue
        if "resource_local_to_scene = true" not in body:
            problems.append(
                f"block.tscn: sub-resource {ident} ({kind}) is not "
                f"resource_local_to_scene - all 36 floors share one object, so "
                f"resizing any block resizes the whole level")

    # And a script that resizes a resource must not be resizing a SHARED one.
    # (The resource_local_to_scene check above is the real fix; this just names
    #  the consequence when someone removes it.)
    if BLOCK_GD.exists() and problems:
        body = re.sub(r"(?m)(?<!\\)#.*$", "", BLOCK_GD.read_text())
        if ".size = " in body:
            problems.append(
                "block.gd writes to that resource's `size` on every resize, so "
                "one shared object means one block resizes all of them")
    return problems


if __name__ == "__main__":
    sys.exit(main())
