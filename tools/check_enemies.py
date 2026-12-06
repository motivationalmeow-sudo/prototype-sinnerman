#!/usr/bin/env python3
"""Check that hounds spawn at a distance, stay on the floor, and chase.

Three reports, one theme: an enemy that behaves in a way the player cannot
answer. None of the existing gates could see any of them, because all three are
about ARITHMETIC across frames rather than about a symbol existing.

  1. SPAWNING ON THE PLAYER. The spawn stagger walked a slot from the arena's
     far edge toward its CENTRE - and the centre is where the player stands when
     a wave begins. By slot 12 a hound appeared 0.4 m from him. This gate
     reproduces that arithmetic from the constants and asserts the closest any
     slot may land is MIN_SPAWN_DISTANCE.

  2. WALKING OFF PLATFORMS. The ledge probe started 0.6 m BELOW the hound's
     feet, so from a raised slab it tested the lower level and found "floor"
     all the way over the edge. This gate asserts the probe starts at the foot
     line, and that a step with no footing is vetoed rather than reversed.

  3. WALKING THE WRONG WAY. Two separate defects wore this one report, and the
     second one survived the first fix:

       a. separation summed freely: two hounds on the same side pushed 4.4 m
          against a chase vector of 1.0, so a hound in a pack walked away.

       b. THE POLARITY WAS INVERTED. The strip is drawn facing LEFT, and
          `sprite.flip_h = true` mirrors it - so flip_h must be TRUE when the
          target is to the RIGHT. Both versions of this code mirrored it the
          wrong way: `velocity.x < 0.0` and then `dist_x < 0.0`. The second fix
          changed WHICH wrong thing the sprite looked at and left the inversion
          in place, which is why the report came back unchanged.

     This gate therefore does not merely check that *a* flip exists. It reads
     which way the art actually faces from the PNG's own ink distribution, and
     then checks the sign of the comparison against it.

    python3 tools/check_enemies.py

Exit code 1 on any violation.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ENEMY = ROOT / "scripts" / "enemy.gd"
DIRECTOR = ROOT / "scripts" / "wave_director.gd"


def code(text: str) -> str:
    return "\n".join(line.split("#", 1)[0] for line in text.split("\n"))


def art_facing(path: Path) -> str | None:
    """Which way does a profile sprite actually face?

    Measured from the INK, not from a comment: the head end of a profile
    drawing carries more mass than the tail end, so the half of the upper body
    with more opaque pixels is the side it is looking at. This is what makes the
    polarity check possible - without it a gate can only prove that *some* flip
    exists, and "flipped the wrong way" is a completely different bug that
    passes that test.
    """
    try:
        from PIL import Image
    except ImportError:
        return None
    im = Image.open(path).convert("RGBA")
    alpha = im.split()[-1]
    w, h = alpha.size
    px = alpha.load()
    left = right = 0
    for y in range(0, h // 2):
        for x in range(w):
            if px[x, y] > 40:
                if x < w // 2:
                    left += 1
                else:
                    right += 1
    if left == right:
        return None
    return "left" if left > right else "right"


def const(text: str, name: str) -> float:
    m = re.search(rf"^const {name}\s*:?=?\s*(?:float\s*=\s*)?([-\d.]+)", text, re.M)
    if m is None:
        m = re.search(rf"^(?:@export )?var {name}: float = ([-\d.]+)", text, re.M)
    if m is None:
        raise SystemExit(f"check_enemies: cannot find {name}")
    return float(m.group(1))


def main() -> int:
    problems: list[str] = []
    enemy = code(ENEMY.read_text())
    director = code(DIRECTOR.read_text())

    # --- 1. spawn distance ------------------------------------------------
    needed = ["MIN_SPAWN_DISTANCE", "ARENA_TRIGGER_RADIUS"]
    missing = [n for n in needed if n not in director]
    if missing:
        problems.append(f"wave_director.gd has no {', '.join(missing)}: the "
                        f"spawn distance cannot be reasoned about")
    else:
        span = const(director, "ARENA_TRIGGER_RADIUS")
        min_dist = const(director, "MIN_SPAWN_DISTANCE")
        if min_dist <= 0.0:
            problems.append("MIN_SPAWN_DISTANCE is not set: nothing stops a "
                            "hound appearing inside the player")
        # The stagger may only eat what is left of the approach after the
        # minimum distance is reserved. Simulate every slot rather than trusting
        # the expression: this is the check that would have caught the original
        # bug, where the arithmetic itself was the defect.
        room = re.search(r"var room: float = ([^\n]+)", director)
        if room is None:
            problems.append(
                "wave_director.gd has no `room` reserve for the spawn stagger: "
                "the stagger can walk a hound from the arena edge all the way to "
                "its centre, which is where the player is standing")
        else:
            expr = room.group(1).strip()
            if "MIN_SPAWN_DISTANCE" not in expr:
                problems.append(
                    f"the spawn stagger's allowance ({expr}) does not reserve "
                    f"MIN_SPAWN_DISTANCE: it can land on the player no matter "
                    f"what the constant says")
            try:
                allowance = eval(expr, {"__builtins__": {}},
                                 {"span": span, "MIN_SPAWN_DISTANCE": min_dist,
                                  "maxf": max, "minf": min})
                closest_seen = None
                for slot in range(40):
                    stagger = (slot * 0.55) % allowance if allowance > 0 else 0.0
                    x = span - stagger
                    closest_seen = x if closest_seen is None else min(closest_seen, x)
                if closest_seen is not None and closest_seen < min_dist:
                    problems.append(
                        f"a spawn slot lands {closest_seen:.2f} m from the arena "
                        f"centre, inside MIN_SPAWN_DISTANCE {min_dist:.2f} m")
            except Exception:
                problems.append(f"cannot evaluate the spawn allowance {expr!r}")
        if "MIN_SPAWN_DISTANCE" not in director.split("func _spawn_point")[1]:
            problems.append(
                "_spawn_point() never enforces MIN_SPAWN_DISTANCE on the result: "
                "every rule above it is a search, and a search can fail")
        # The outward walk, not inward.
        spawn_fn = director.split("func _spawn_point")[1].split("func ")[0]
        if "x -= side" in spawn_fn:
            problems.append(
                "_spawn_point() steps INWARD (x -= side) when the far edge is a "
                "gap - inward is the arena centre, where the player is. It must "
                "step outward, into the dark")

    # --- 2. ledge safety --------------------------------------------------
    gap_fn = enemy.split("func _gap_ahead")[1].split("\nfunc ")[0]
    if "global_position.y" not in gap_fn:
        problems.append(
            "_gap_ahead() does not probe from the hound's own foot line: from a "
            "raised slab it tests the level below and reports floor over the "
            "edge, so hounds walk off platforms")
    if re.search(r"y - 0\.6", gap_fn):
        problems.append("_gap_ahead() probes 0.6 m below the feet - that is the "
                        "stand-in for the slab's own surface, not the bottom of "
                        "the world")
    if "_has_footing" not in enemy:
        problems.append(
            "enemy.gd has no _has_footing() test: nothing vetoes a step that "
            "would carry a hound over a lip")
    elif "want_x = 0.0" not in enemy:
        problems.append(
            "a step without footing does not stop the hound: it is reversed "
            "into a creep, which walks them over the edge anyway")
    if "is_on_floor()" not in enemy.split("if is_on_floor():")[0][-400:]:
        pass  # the footing veto is inside a floor test, checked by target text

    # --- 3. chase, not scatter -------------------------------------------
    if "clampf(push * separation_strength" not in enemy:
        problems.append(
            "enemy.gd adds separation to the chase vector unclamped: two hounds "
            "on the same side total 4.4 m of push against 1.0 of chase, so a "
            "hound in a pack walks away from the player")
    if "var should_face_left: bool = velocity.x < 0.0" in enemy:
        problems.append(
            "the sprite faces its VELOCITY: a hound shoved backwards turns its "
            "back on the player and reads as walking the wrong way. It must "
            "face the target")
    # --- polarity: computed from the ART, not from a comment ------------
    facing = art_facing(ROOT / "assets" / "sprites" / "hound.png")
    if facing is None:
        problems.append("cannot read assets/sprites/hound.png to determine "
                        "which way the hound art faces")
    else:
        # flip_h mirrors, so the mirror must be ON when the target is opposite
        # the direction the art already points.
        wants_mirror_when_target_is_right = facing == "left"
        m = re.search(r"var should_mirror: bool = dist_x\s*([<>])\s*0\.0", enemy)
        if m is None:
            problems.append(
                "enemy.gd has no `var should_mirror: bool = dist_x <op> 0.0`: "
                "the facing test must be a comparison this gate can check")
        else:
            mirrors_when_positive = m.group(1) == ">"
            if mirrors_when_positive != wants_mirror_when_target_is_right:
                problems.append(
                    f"the hound art faces {facing.upper()}, so the sprite must "
                    f"be mirrored when the target is to the "
                    f"{'RIGHT' if wants_mirror_when_target_is_right else 'LEFT'}"
                    f" - but the code mirrors when dist_x {m.group(1)} 0.0. "
                    f"This is the inverted-polarity bug that survived a fix, "
                    f"because the fix changed what it looked at and not which "
                    f"way flip_h points")
        if "sprite.flip_h" in enemy and "_face_left" in enemy:
            problems.append(
                "enemy.gd still has a `_face_left` variable while assigning it "
                "to flip_h: flip_h = true means the sprite faces RIGHT, so a "
                "name that says 'left' inverts every assignment against it")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1
    print(f"check_enemies: hounds spawn >= {min_dist:.1f} m out, test footing at "
          f"their own feet, and never let separation outvote the chase")
    return 0


if __name__ == "__main__":
    sys.exit(main())
