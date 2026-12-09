#!/usr/bin/env python3
"""The smite must be visible, and it must point the way he swings.

The attack sheet used to be drawn front-on - shoulders square to the camera,
both arms out symmetrically - so the pose had no direction and mirroring it for
"facing left" changed nothing. That is why the smite once read as him standing
still, and why the strike was carried by a directional particle burst.

The sheet is now hand-drawn in profile with a real sword arc, so the drawing
carries the motion. The burst stays, but its job changed from *substituting*
for the animation to *heralding* the impact:

  1. a strike node exists in the player scene, and the script fires it;
  2. it is emitted toward `_attack_facing`, not in a fixed direction, so a
     left-hand swing does not flash to the right;
  3. the animation is still played - the burst is a cue on top of the sheet,
     not a replacement for it;
  4. the burst fires ON THE STRIKE FRAME, not on the button press: with the
     swing now on screen, a spark at the top of the wind-up lands a third of a
     second before the blade arrives;
  5. the strike frame is a frame the loaded strip actually has;
  6. the sword's drawn reach matches `attack_reach`, so the blade hits what it
     visibly passes through. Art and hitbox drift apart silently otherwise -
     the player sees the sword miss something it damages, or pass through
     something it does not.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLAYER = ROOT / "scripts" / "player.gd"
SCENE = ROOT / "scenes" / "player.tscn"

BURST = "SmiteArc"


def strip_comments(source: str) -> str:
    return re.sub(r"(?m)(?<!\\)#.*$", "", source)


def check() -> list[str]:
    problems: list[str] = []
    code = strip_comments(PLAYER.read_text())
    scene = SCENE.read_text()

    # --- 1. the node is in the scene and the script knows about it -------
    if f'name="{BURST}"' not in scene:
        problems.append(f"player.tscn: no {BURST} node - the smite has nothing "
                        f"to show, because the sheet cannot show direction")
    if f"${BURST}" not in code:
        problems.append(f"player.gd: {BURST} is never referenced, so it would "
                        f"never fire")

    # --- 2. try_attack fires it ------------------------------------------
    attack = re.search(r"func try_attack\(\)[\s\S]*?\n\n\n", code)
    if attack is None:
        problems.append("player.gd: cannot find try_attack()")
        return problems
    body = attack.group(0)
    # The burst may be fired from try_attack() directly, or deferred to the
    # strike window via a flag - both are legitimate, but one of them must
    # happen, and nothing else may quietly drop it.
    defers = "_smite_pending = true" in body
    fires_here = "_play_smite_arc()" in body
    if not (defers or fires_here):
        problems.append("player.gd: try_attack() never plays the strike burst")
    if defers and "_play_smite_arc()" not in code.replace(body, ""):
        problems.append("player.gd: the swing defers the burst but nothing "
                        "fires it - the spark never happens")
    if defers and "_smite_pending" not in code.replace(body, ""):
        problems.append("player.gd: _smite_pending is set but never consumed")
    if "_play_reaction(_attack_anim)" not in body:
        problems.append("player.gd: try_attack() no longer plays the attack "
                        "sheet - the burst is a cue on top of it, not a swap")
    if "_set_facing(_attack_facing.x)" not in body:
        problems.append("player.gd: try_attack() does not set the facing before "
                        "the swing")

    # --- 3. the burst follows the swing direction ------------------------
    arc = re.search(r"func _play_smite_arc\(\)[\s\S]*?\n\n\n", code)
    if arc is None:
        problems.append("player.gd: no _play_smite_arc()")
        return problems
    arc_body = arc.group(0)
    if not re.search(r"direction\s*=\s*Vector3\(\s*dir", arc_body):
        problems.append("player.gd: _play_smite_arc() does not aim the burst "
                        "along the swing - a left swing would flash right")
    if "_attack_facing" not in arc_body:
        problems.append("player.gd: _play_smite_arc() ignores _attack_facing, "
                        "so the burst cannot follow the swing")
    if "emitting = true" not in arc_body:
        problems.append("player.gd: _play_smite_arc() never turns the burst on")
    if "restart()" not in arc_body:
        problems.append("player.gd: _play_smite_arc() never restarts the "
                        "one-shot, so only the first smite of a run shows")

    # --- 4/5. the spark lands on the real strike frame --------------------
    problems.extend(check_strike_frame(code))

    return problems


def check_strike_frame(code: str) -> list[str]:
    """The burst must fire when the blade connects, on a frame that exists."""
    problems: list[str] = []
    meta_path = ROOT / "assets" / "placeholders" / "sprites" / "character" / "attack.json"
    if not meta_path.exists():
        return [f"missing {meta_path.relative_to(ROOT)} - the swing sheet the "
                f"strike frame is measured against"]
    meta = json.loads(meta_path.read_text())
    frames = int(meta["frames"])

    m = re.search(r"@export var attack_hit_frame: int = (\d+)", code)
    if not m:
        problems.append("player.gd: no attack_hit_frame, so the strike window "
                        "is not tied to the drawn swing")
        return problems
    hit_frame = int(m.group(1))
    if not 1 <= hit_frame <= frames:
        problems.append(f"player.gd: attack_hit_frame = {hit_frame} but the "
                        f"swing strip has {frames} frames")

    # The burst must be fired by the strike itself, not by the button press -
    # either inline in the progress window, or from the _strike() helper that
    # window calls.
    if "_play_smite_arc()" in code:
        strike = re.search(r"func _strike\(\)[\s\S]*?\n\n\n", code)
        window = re.search(r"if progress >= window:[\s\S]{0,400}", code)
        fired_on_strike = (
            (strike is not None and "_play_smite_arc()" in strike.group(0))
            or (window is not None and "_play_smite_arc()" in window.group(0)))
        if not fired_on_strike:
            problems.append("player.gd: the burst does not fire in the strike "
                            "window, so the spark and the blade disagree")
    problems.extend(check_art_reach(meta))
    # And the window must come from the clip, not a hand-typed fraction.
    if "_refresh_strike_window" not in code:
        problems.append("player.gd: the strike window is a constant rather than "
                        "a frame index; redrawing the sheet would silently move "
                        "the hit")
    return problems


def check_art_reach(meta: dict) -> list[str]:
    """Does the drawn sword reach as far as the hitbox does?

    Measured from the strip: the body's centre is where the feet are, and the
    furthest ink on the strike frame is the tip of the blade. Both are converted
    to metres with the same metres-per-cell-pixel the runtime uses
    (body_height_m / reference standing ink).
    """
    from PIL import Image
    import numpy as np

    problems: list[str] = []
    code = PLAYER.read_text()
    body_m = re.search(r"@export var character_height: float = ([\d.]+)", code)
    reach = re.search(r"@export var attack_reach: float = ([\d.]+)", code)
    if reach is None:
        return ["player.gd: no attack_reach to compare the drawing against"]
    attack_reach = float(reach.group(1))
    body_height = float(body_m.group(1)) if body_m else 1.62

    idle_path = ROOT / "assets" / "placeholders" / "sprites" / "character" / "idle.json"
    if not idle_path.exists():
        return problems
    idle_meta = json.loads(idle_path.read_text())
    # The FIGURE's height, not the ink: the idle sheet holds a sword above his
    # head, so its ink is taller than the character and would understate every
    # drawn reach by that much.
    idle_figure = float(idle_meta.get("body_height_px")
                        or idle_meta["ink_height_px"])
    metres_per_px = body_height / idle_figure

    strip = ROOT / "assets" / "placeholders" / "sprites" / "character" / meta["strip"]
    if not strip.exists():
        return problems
    img = np.array(Image.open(strip).convert("RGBA"))
    cw = int(meta["cell_width"])
    hit_index = int(re.search(r"attack_hit_frame: int = (\d+)", code).group(1)) - 1
    hit_index = max(0, min(hit_index, int(meta["frames"]) - 1))
    a = img[:, hit_index * cw:(hit_index + 1) * cw, 3] > 40
    if not a.any():
        return problems
    rows = np.where(a.any(axis=1))[0]
    feet = np.where(a[rows.max() - 6:rows.max() + 1].any(axis=0))[0]
    if feet.size == 0:
        return problems
    centre = (feet.min() + feet.max()) / 2.0
    tip = np.where(a.any(axis=0))[0].max()
    drawn = (tip - centre) * metres_per_px

    # 25% is generous on purpose: the arc is a sweep, so its furthest ink is
    # past the point of contact. What this catches is the blade and the hitbox
    # describing different weapons.
    if drawn <= 0.0 or abs(drawn - attack_reach) / attack_reach > 0.25:
        problems.append(
            f"the sword reaches {drawn:.2f} m in the drawing but attack_reach "
            f"is {attack_reach:.2f} m - the blade would hit things it visibly "
            f"misses, or miss things it passes through")
    return problems


def main() -> int:
    for path in (PLAYER, SCENE):
        if not path.exists():
            print(f"check_smite: missing {path.relative_to(ROOT)}")
            return 1
    problems = check()
    print()
    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    print("check_smite: the strike is visible and follows the swing")
    return 0


if __name__ == "__main__":
    sys.exit(main())
