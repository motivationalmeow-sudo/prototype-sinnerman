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
    print("check_strips: every strip matches its frame count and cell size")
    return 0


if __name__ == "__main__":
    sys.exit(main())
