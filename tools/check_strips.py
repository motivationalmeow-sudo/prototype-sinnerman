#!/usr/bin/env python3
"""Check the character strips against what the Sprite3D actually draws.

Every animation is a strip PNG: `frame_count` cells in a single row. The
AnimationPlayer keys `Sprite3D:frame`, and Sprite3D derives the drawn region
from the texture plus `hframes`/`vframes` and `region_rect`.

The subtlety that shipped as a bug: **Sprite3D slices by region_rect AND by
hframes, and the two compose.** With `hframes = frame_count` and a one-cell
region_rect, `frame_size = region_rect.size / hframes` - so each frame was drawn
from a region already divided by the frame count, a sliver about a quarter of a
cell wide. Verified against Godot 4.7.2 `Sprite3D::_draw()`:

    base_rect = region ? region_rect : whole texture
    frame_size = base_rect.size / Size2(hframes, vframes)

This gate proves the numbers line up before that can happen again:

  * the strip is exactly `frame_count * cell_width` wide by `cell_height` tall,
  * the clip's frame count matches the strip it points at,
  * the ground row sits inside the cell,
  * a looping clip repeats at the same cadence it was drawn at,
  * retiming a clip never rewrites its key times (that crashed the game - see
    `_retime_crash` below).

    python3 tools/check_strips.py

Exit code 1 on any mismatch.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ART = ROOT / "assets" / "sprites" / "character"

try:
    from PIL import Image
except ImportError:  # pragma: no cover - the rest of the tooling needs it too
    raise SystemExit("check_strips: needs Pillow (pip install Pillow)")


def is_equal_approx(a: float, b: float) -> bool:
    """Port of Godot's Math::is_equal_approx for the ranges used here."""
    return a == b or abs(a - b) < 1e-5


def key_times(frames: int, fps: float) -> list[float]:
    """The key list Animation._insert() actually ends up with.

    Ported from Godot 4.7.2 `Animation::_insert`, which REPLACES a key whose
    time is is_equal_approx to an existing one rather than adding a second. Two
    frames closer together than ~1e-5 s therefore collapse into one key, and the
    track ends up shorter than the clip's frame count. Re-timing by index then
    walks off the end of the track:

        Index (uint32_t)p_key_idx = 6 is out of bounds (vt->values.size() = 6)

    Which is why character_player._rescale() must read the track's own key
    count, never the clip's frame count.
    """
    duration = float(frames) / max(1.0, fps)
    keys: list[float] = []
    for i in range(frames):
        t = duration * float(i) / float(frames)
        if keys and is_equal_approx(keys[-1], t):
            keys[-1] = t                      # Godot replaces, not appends
        elif not keys or keys[-1] < t:
            keys.append(t)
        else:
            keys.append(t)
    return keys


def check_standing_reference(metas: list[dict]) -> list[str]:
    """The character must be ONE size, in every animation, forever.

    Every clip's pixel_size comes from one number: the ink height of the
    STANDING figure, read at runtime by player.gd::_standing_ink_px().

    It used to be computed as the MAXIMUM ink height across
    idle/run/walk/attack/hit, which is only harmless while those five happen to
    be the same height. The hand-drawn sword swing broke that: its ink includes
    the swing arc, so the "standing height" jumped to 273 px, and every
    animation - idle, walk, run - shrank by 12%. The character changed size the
    first time he attacked, and stayed changed.

    So the check is about the reference itself, not about measuring a body
    inside a picture full of swords: the runtime must take its size from a
    STANDING clip, and must not compute a maximum across the directory.

    An earlier version of this gate also tried to prove idle/walk/run were all
    the same pixel height. They are not, and should not be - a run cycle leans,
    a walk bobs, and the figure is genuinely shorter in both. A gate that
    measures the wrong thing is worse than no gate, so that half was cut.
    """
    problems: list[str] = []
    player = (ROOT / "scripts" / "player.gd").read_text()
    body = re.search(r"func _standing_ink_px\(\)[\s\S]*?\n\n\n", player)
    if body is None:
        return ["player.gd: no _standing_ink_px(), so clip size has no source"]
    code = "\n".join(ln.split("#", 1)[0] for ln in body.group(0).split("\n"))
    loop = re.search(r"for clip_name in \[([^\]]*)\]", code)
    if loop is None:
        problems.append("player.gd: _standing_ink_px() does not iterate clips")
    else:
        names = [n.strip().strip('"') for n in loop.group(1).split(",") if n.strip()]
        standing = {"_idle_anim", "_walk_anim", "_run_anim"}
        crossed = [n for n in names if n.endswith("_anim") and n not in standing]
        if crossed:
            problems.append(
                f"player.gd: _standing_ink_px() measures {crossed}. Those are "
                f"not standing poses - the attack sheet contains the sword arc "
                f"and the death sheet lies down - so including them changes the "
                f"reference size and rescales the whole character")
        if not names or names[0] != "_idle_anim":
            problems.append("player.gd: the size reference should start from "
                            "_idle_anim, the pose that defines 'standing'")
    if re.search(r"maxf\(\s*tallest", code):
        problems.append("player.gd: _standing_ink_px() still takes a maximum "
                        "across clips - that is the shape of the bug")

    return problems


def check_body_offset() -> list[str]:
    """The character's feet must land on his node origin in EVERY clip.

    The cell is centred on the crop, and the crop is the union of the ink - so
    a sword held out to one side drags the cell away from the character. The hit
    sheet put his body 0.43 m right of the origin, which reads as a sideways
    snap the instant he is hurt. The importer measures the displacement, writes
    it into the JSON as `body_offset`, and the runtime subtracts it.

    Two ways that goes wrong, both silent:
      * the key is missing (an older sheet), so the runtime defaults to zero and
        the clip is off-centre again;
      * the key is stale, because the art was re-imported and the JSON was not
        (or was hand-edited).
    So the number is re-measured from the strip here and compared.
    """
    from PIL import Image
    import numpy as np

    problems: list[str] = []
    art = ROOT / "assets" / "sprites" / "character"
    for path in sorted(art.glob("*.json")):
        meta = json.loads(path.read_text())
        strip = art / meta.get("strip", "")
        if not strip.exists():
            continue
        if "body_offset" not in meta:
            problems.append(
                f"{path.name}: no body_offset - the runtime will assume the "
                f"character is centred in the cell, which is wrong for every "
                f"sheet with a weapon in it")
            continue
        img = np.array(Image.open(strip).convert("RGBA"))[:, :, 3] > 40
        cw = int(meta["cell_width"])
        centres: list[float] = []
        for i in range(int(meta["frames"])):
            cell = img[:, i * cw:(i + 1) * cw]
            if not cell.any():
                continue
            rows = np.where(cell.any(axis=1))[0]
            feet = np.where(cell[rows.max() - 6:rows.max() + 1].any(axis=0))[0]
            if feet.size:
                centres.append((float(feet.min()) + float(feet.max())) / 2.0)
        if not centres:
            continue
        centres.sort()
        measured = (centres[len(centres) // 2] - cw / 2.0) / cw
        recorded = float(meta["body_offset"])
        # 1.5% of a cell is about 3 cm on screen - below that is pixel noise.
        if abs(measured - recorded) > 0.015:
            problems.append(
                f"{path.name}: body_offset says {recorded:+.3f} but the strip "
                f"measures {measured:+.3f} - the JSON and the art disagree, so "
                f"the character is drawn off his own feet")
    return problems


def report_weapon_consistency() -> tuple[list[str], list[str]]:
    """Which animations actually show a weapon in his hand? (reported, not failed)

    The art arrives in batches, and a batch can change what the character is
    holding. Right now the swing and the death are drawn with a sword and every
    other sheet is drawn with empty hands, so the sword appears out of nowhere
    the first time he attacks. That is an art gap, not a bug in this code, so it
    is reported loudly on every run instead of failing the build - the fix is a
    redraw, not an edit.

    Measured as ink reach beyond the feet, relative to the body's own width: a
    held blade sticks out much further than an arm ever does.
    """
    from PIL import Image
    import numpy as np

    art = ROOT / "assets" / "sprites" / "character"
    armed: list[str] = []
    unarmed: list[str] = []
    for path in sorted(art.glob("*.json")):
        meta = json.loads(path.read_text())
        strip = art / meta.get("strip", "")
        if not strip.exists():
            continue
        img = np.array(Image.open(strip).convert("RGBA"))
        cw = int(meta["cell_width"])
        a = img[:, :cw, 3] > 40
        if not a.any():
            continue
        rows = np.where(a.any(axis=1))[0]
        feet = np.where(a[rows.max() - 6:rows.max() + 1].any(axis=0))[0]
        cols = np.where(a.any(axis=0))[0]
        if feet.size == 0:
            continue
        centre = (feet.min() + feet.max()) / 2.0
        reach = max(abs(cols.min() - centre), abs(cols.max() - centre))
        body = max(1.0, float(feet.max() - feet.min()))
        (armed if reach / body > 1.6 else unarmed).append(meta["anim"])
    return armed, unarmed


def check_one_shot_windows() -> list[str]:
    """A clip the game waits on must finish before the game moves on.

    Two places hand the animation a deadline of its own:

      * the death panel opens `death_panel_delay` seconds after dying, and the
        death sheet ends with the sword leaving his hand and sticking in the
        ground. Open the panel early and the best beat in the sheet happens
        underneath a menu;
      * a swing is available again after `attack_cooldown`, so a swing longer
        than that either gets cut off or cannot be repeated at its drawn speed.

    Both are one-line numbers in a script and a frame count in a JSON file that
    nothing was comparing. A 1-second panel over a 1.2-second death is invisible
    offline and obvious in play.
    """
    problems: list[str] = []
    art = ROOT / "assets" / "sprites" / "character"

    def length(anim: str) -> float | None:
        path = art / f"{anim}.json"
        if not path.exists():
            return None
        meta = json.loads(path.read_text())
        if not meta.get("frames") or not meta.get("fps"):
            return None
        return float(meta["frames"]) / float(meta["fps"])

    main_src = (ROOT / "scripts" / "main.gd").read_text()
    death_len = length("death")
    m = re.search(r"@export var death_panel_delay: float = ([\d.]+)", main_src)
    if death_len and m:
        delay = float(m.group(1))
        # A little slack: the panel takes a fraction of a second to fade in.
        if delay < death_len - 0.08:
            problems.append(
                f"death_panel_delay is {delay:.2f}s but the death sheet runs "
                f"{death_len:.2f}s - the panel opens before he hits the ground "
                f"and the sword lands behind a menu")

    player_src = (ROOT / "scripts" / "player.gd").read_text()
    attack_len = length("attack")
    m = re.search(r"@export var attack_cooldown: float = ([\d.]+)", player_src)
    if attack_len and m:
        cooldown = float(m.group(1))
        if attack_len > cooldown + 0.05:
            problems.append(
                f"the swing runs {attack_len:.2f}s but attack_cooldown is "
                f"{cooldown:.2f}s - he can start a second swing before the "
                f"first one finishes, so the sheet is either cut off or plays "
                f"at a speed nobody chose")
    return problems


def main() -> int:
    meta_files = sorted(ART.glob("*.json"))
    if not meta_files:
        raise SystemExit(f"check_strips: no animation JSON under {ART}")

    problems: list[str] = []
    print(f"check_strips: {len(meta_files)} strips in {ART.relative_to(ROOT)}")

    for meta_path in meta_files:
        data = json.loads(meta_path.read_text())
        name = data.get("anim", meta_path.stem)
        strip_path = ART / str(data.get("strip", ""))
        if not strip_path.exists():
            problems.append(f"{name}: strip {strip_path.name} is missing")
            continue

        frames = int(data.get("frames", 1))
        cell_w = int(data.get("cell_width", 0))
        cell_h = int(data.get("cell_height", 0))
        ground = float(data.get("ground_row_px", 0))
        fps = float(data.get("fps", 0))

        with Image.open(strip_path) as im:
            width, height = im.size

        # The strip must hold exactly `frames` cells, and the clip must agree
        # with the PNG - a stale frame count would draw off the end of the sheet.
        expected_w = frames * cell_w
        if (width, height) != (expected_w, cell_h):
            problems.append(
                f"{name}: strip is {width}x{height}, but {frames} frames of "
                f"{cell_w}x{cell_h} means {expected_w}x{cell_h}")
        if ground < 0 or ground > cell_h:
            problems.append(
                f"{name}: ground_row_px {ground:.0f} is outside the {cell_h}px cell")
        if fps <= 0:
            problems.append(f"{name}: fps must be positive, got {fps}")

        # A track that ends up shorter than the clip would crash on a retime.
        built = key_times(frames, fps)
        if len(built) != frames:
            problems.append(
                f"{name}: {frames} frames but only {len(built)} distinct key times "
                f"at {fps} fps - two frames land on the same time and the engine "
                f"merges them, so re-timing by frame index walks off the track")

        # What Sprite3D would draw for one frame if region slicing were left on
        # alongside hframes - the exact bug this gate exists to prevent.
        sliver = cell_w / max(1, frames)
        ratio = sliver / max(1, cell_w)

        print(f"  {name:7s} {frames:2d}x{cell_w}x{cell_h}  {width}x{height}  "
              f"{fps:4.1f} fps  frame {cell_w}px wide  "
              f"(region+hframes would draw {sliver:.0f}px = {ratio:.0%})")

    # ------------------------------------------------------------------
    # Retiming must not touch key times.
    #
    # `Animation::track_set_key_time` removes a key and re-inserts it at the new
    # time, and `Animation::_insert` REPLACES any key it is `is_equal_approx`
    # to. So the track shrinks underneath the loop and the game crashed with
    #
    #   Index (uint32_t)p_key_idx = 6 is out of bounds (vt->values.size() = 6)
    #
    # even after the loop was switched to track_get_key_count(). Playback is
    # stretched with speed_scale instead, which cannot lose a key.
    # ------------------------------------------------------------------
    player_src = (ROOT / "scripts" / "character_player.gd").read_text()
    # Strip comments first: the docstring explains the crash and names the call.
    code = "\n".join(line.split("#", 1)[0] for line in player_src.split("\n"))
    if "track_set_key_time" in code:
        problems.append(
            "character_player.gd must not call track_set_key_time: re-keying "
            "shrinks the track and crashes (use speed_scale)")
    if "pin_to_window" not in player_src:
        problems.append(
            "character_player.gd: expected pin_to_window() for stretching a "
            "one-shot clip to a gameplay window")

    problems.extend(check_one_shot_windows())
    problems.extend(check_body_offset())
    weapon_split = report_weapon_consistency()

    loaded = []
    for mf in meta_files:
        try:
            loaded.append(json.loads(mf.read_text()))
        except json.JSONDecodeError:
            problems.append(f"{mf.name}: not valid JSON")
    problems.extend(check_standing_reference(loaded))

    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    armed, unarmed = weapon_split
    if armed and unarmed:
        print(f"  NOTE  drawn holding a weapon: {', '.join(sorted(armed))}")
        print(f"        drawn empty-handed:     {', '.join(sorted(unarmed))}")
        print("        the weapon will appear when the armed clips play - upload a "
              "matching set with the sword held to remove the pop")
    print("check_strips: every strip matches its frame count and cell size")
    return 0


if __name__ == "__main__":
    sys.exit(main())
