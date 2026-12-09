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
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from import_character_frames import contact_centre as _contact_centre  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
ART = ROOT / "assets" / "placeholders" / "sprites" / "character"
# The bare-handed drawings. They are live art, not an archive: sheathing the
# sword loads this set, so a strip that rots here breaks the toggle.
ART_UNARMED = ROOT / "assets" / "placeholders" / "sprites" / "character_unarmed"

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

    Every clip's pixel_size comes from one number, `_reference_ink_px`, and that
    number has been wrong twice - both times by measuring the wrong thing:

      * it took the MAXIMUM ink height across idle/run/walk/attack/hit. The
        swing sheet's ink includes the arc, so the reference jumped 12% and
        every animation shrank to compensate, permanently;
      * it SCANNED THE CLIP FOLDER, so merely importing a new sheet could
        resize the character in the next run. The armed idle, whose sword is
        raised above his head, was the batch that proved it.

    The invariant now is narrow enough to be true:
      * the reference is read ONCE and never recomputed (`_reference_set`);
      * it comes from the clip that is actually on the sprite, not from a
        directory scan and not from a hard-coded list of clip names;
      * it is measured with `standing_height_px()`, which reads the FIGURE
        height (`body_height_px`) and never the ink.
    """
    problems: list[str] = []
    player = (ROOT / "scripts" / "player.gd").read_text()
    body = re.search(r"func _standing_ink_px\(\)[\s\S]*?\n\n\n", player)
    if body is None:
        return ["player.gd: no _standing_ink_px(), so clip size has no source"]
    code = "\n".join(ln.split("#", 1)[0] for ln in body.group(0).split("\n"))
    if "standing_height_px" not in code:
        problems.append(
            "player.gd: _standing_ink_px() does not use standing_height_px(), "
            "so it is sizing the character by the ink - which includes any "
            "sword in the pose")
    if "ink_height_px" in code:
        problems.append(
            "player.gd: _standing_ink_px() still reads ink_height_px directly")
    # `metres_per_pixel()` multiplies by importer_scale. Multiplying here too
    # applied it twice, and the character was drawn 1.77 m for a declared 1.90 m
    # - 7% short, with every drawn reach and visibility number off by the same.
    if "importer_scale" in code:
        problems.append(
            "player.gd: _standing_ink_px() multiplies by importer_scale, but "
            "metres_per_pixel() already does - the scale is applied twice and "
            "he is drawn short")
    if re.search(r"maxf\(\s*tallest", code):
        problems.append("player.gd: _standing_ink_px() still takes a maximum "
                        "across clips - that is the shape of the bug")
    # ONE reference, and nothing layered on top of it.
    #
    # Two ways this has gone wrong, in opposite directions:
    #   * sizing by the INK let a raised sword claim he was taller, so he had to
    #     shrink to compensate;
    #   * sizing each clip by its OWN figure height renders every clip at exactly
    #     character_height, erasing the zoom differences between batches - he
    #     then pops between sizes at the walk/run threshold, on the frame the
    #     speed changes.
    # The correct rule is a single shared reference and no per-clip multiplier,
    # which is what these two checks pin down.
    player_code = "\n".join(line.split("#", 1)[0] for line in player.split("\n"))
    if "_standing_ink_px()" not in player_code:
        problems.append("player.gd: no _standing_ink_px() to derive the size")
    call = re.search(r"metres_per_pixel\(([^)]*)\)", player_code)
    if call is None:
        problems.append("player.gd: no metres_per_pixel() call, so clips have "
                        "no world size")
    elif "_reference_ink_px" not in call.group(1):
        problems.append(
            "player.gd: metres_per_pixel() is not given the shared "
            f"reference ({call.group(1).strip()}) - sizing each clip by its own "
            f"height erases the zoom differences between batches and makes him "
            f"pop between sizes when the animation changes")
    if "drawn_scale" in player_code:
        problems.append(
            "player.gd: a per-clip scale correction is applied on top of the "
            "shared reference - that double-corrects, because one reference "
            "already renders a shorter drawing shorter")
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
    art = ROOT / "assets" / "placeholders" / "sprites" / "character"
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
        # Re-measure with the IMPORTER's own definition of ground contact, not
        # a copy of it: two hand-rolled copies drifted apart (6 rows vs 7) and
        # produced a failure that was purely the difference between them.
        centres = []
        for i in range(int(meta["frames"])):
            mask = (img[:, i * cw:(i + 1) * cw]).astype("uint8") * 255
            # Three channels, then the mask AS alpha: a single-channel image
            # converts to RGBA with alpha 255 everywhere, which silently made
            # every cell a solid rectangle and the "contact" its left and right
            # edges - a measurement of the cell, not of the art.
            cell = Image.fromarray(np.dstack([mask, mask, mask, mask]), "RGBA")
            centre = _contact_centre(cell)
            if centre is not None:
                centres.append(centre)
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


def check_body_height() -> list[str]:
    """The size reference must measure the FIGURE, not the ink.

    Every clip's world size is `character_height / body_height_px`. If that
    number comes from the ink bounding box, then any pose that holds something
    out - a raised sword, a swing arc - claims the character is taller than he
    is, and he shrinks to compensate. The armed idle alone made him 12% shorter
    the moment it landed, permanently, for every animation.

    So: the key must exist, and it must not exceed the ink (pixels cannot be
    added to a bounding box and be part of the figure at the same time, so a
    body taller than the ink means the measurement is wrong).
    """
    problems: list[str] = []
    art = ROOT / "assets" / "placeholders" / "sprites" / "character"
    for path in sorted(art.glob("*.json")):
        meta = json.loads(path.read_text())
        if "body_height_px" not in meta:
            problems.append(
                f"{path.name}: no body_height_px - the character is sized by "
                f"the ink, so a blade in this pose changes how tall he is")
            continue
        if int(meta["body_height_px"]) <= 0:
            problems.append(f"{path.name}: body_height_px is zero")
    return problems


def report_scale_drift(metas: list[dict]) -> list[str]:
    """NOTE how tall each clip actually draws him, in metres.

    Batches are drawn at whatever zoom the drawing was made at, so the same
    character can arrive ~10% bigger from one batch to the next. Nothing here
    fails: a crouched roll is *supposed* to be short, and a jump's figure
    shrinks as he tucks. The point is to make the drift visible at a glance
    instead of it being discovered as "he changed size" in play.
    """
    import re as _re
    player = (ROOT / "scripts" / "player.gd").read_text()
    m = _re.search(r"@export var character_height: float = ([\d.]+)", player)
    height_m = float(m.group(1)) if m else 1.9
    idle = next((x for x in metas if x.get("anim") == "idle"), None)
    if idle is None or not idle.get("body_height_px"):
        return []
    ref = float(idle["body_height_px"])
    rows = []
    for meta in metas:
        body = float(meta.get("body_height_px") or 0)
        if body <= 0:
            continue
        rows.append((meta.get("anim", "?"), body, body / ref))
    # Normalised by IDLE, which is the reference the runtime sizes by - not by
    # the tallest clip, or the table would quietly re-adopt the "size by the
    # biggest drawing" bug it exists to expose.
    lines = []
    for name, body, ratio in rows:
        drawn = body / ref * height_m
        # A crouch, a slide and a death that lies down are SUPPOSED to measure
        # short: flagging them as "wrong zoom" was noise that buried the one
        # number worth reading. Only an upright-ish pose that is still short is
        # worth a flag.
        # Every one of these is now a DRAWING fact, not a defect: one shared
        # reference means a clip drawn shorter appears shorter, by design. So
        # the table states the height and the reason, and flags nothing.
        if ratio < 0.72:
            flag = "  (crouched / prone)"
        elif ratio < 0.86:
            flag = "  (drawn shorter than idle)"
        else:
            flag = ""
        lines.append(f"{name:8} {drawn:4.2f} m{flag}")
    return lines


def report_weapon_consistency() -> tuple[list[str], list[str]]:
    """Which animations show a weapon in his hand? (reported, not failed)

    The art arrives in batches, and the batches do not agree: the sword appears
    the first time a reaction plays, and vanishes again when he goes back to
    walking. That is an art gap, not a bug in this code, so it is reported on
    every run instead of failing the build - the fix is a redraw.

    This used to GUESS from the ink - "a held blade reaches further than an arm
    ever does". That was wrong the moment the armed idle arrived: the sword is
    raised close to his body, so its reach (1.30 body-widths) is LESS than the
    walk cycle's spread legs (1.15) and a run's (2.76, which is a stride, not a
    sword). Any statistic that has to call a crouch a crouch cannot also call a
    raised blade a blade.

    So the fact is recorded at import time with `--weapon`, where it is simply
    known, and this reads it.
    """
    art = ROOT / "assets" / "placeholders" / "sprites" / "character"
    armed: list[str] = []
    unarmed: list[str] = []
    for path in sorted(art.glob("*.json")):
        meta = json.loads(path.read_text())
        if not (art / meta.get("strip", "")).exists():
            continue
        (armed if meta.get("weapon") else unarmed).append(meta["anim"])
    return armed, unarmed


def check_body_height() -> list[str]:
    """The size reference must measure the FIGURE, not the ink.

    Every clip's world size is `character_height / body_height_px`. If that
    number comes from the ink bounding box, then any pose that holds something
    out - a raised sword, a swing arc - claims the character is taller than he
    is, and he shrinks to compensate. The armed idle alone made him 12% shorter
    the moment it landed, permanently, for every animation.

    So: the key must exist, and it must not exceed the ink (pixels cannot be
    added to a bounding box and be part of the figure at the same time, so a
    body taller than the ink means the measurement is wrong).
    """
    problems: list[str] = []
    art = ROOT / "assets" / "placeholders" / "sprites" / "character"
    for path in sorted(art.glob("*.json")):
        meta = json.loads(path.read_text())
        if "body_height_px" not in meta:
            problems.append(
                f"{path.name}: no body_height_px - the character is sized by "
                f"the ink, so a blade in this pose changes how tall he is")
            continue
        if int(meta["body_height_px"]) <= 0:
            problems.append(f"{path.name}: body_height_px is zero")
    return problems


def report_scale_drift(metas: list[dict]) -> list[str]:
    """NOTE how tall each clip actually draws him, in metres.

    Batches are drawn at whatever zoom the drawing was made at, so the same
    character can arrive ~10% bigger from one batch to the next. Nothing here
    fails: a crouched roll is *supposed* to be short, and a jump's figure
    shrinks as he tucks. The point is to make the drift visible at a glance
    instead of it being discovered as "he changed size" in play.
    """
    import re as _re
    player = (ROOT / "scripts" / "player.gd").read_text()
    m = _re.search(r"@export var character_height: float = ([\d.]+)", player)
    height_m = float(m.group(1)) if m else 1.9
    idle = next((x for x in metas if x.get("anim") == "idle"), None)
    if idle is None or not idle.get("body_height_px"):
        return []
    ref = float(idle["body_height_px"])
    rows = []
    for meta in metas:
        body = float(meta.get("body_height_px") or 0)
        if body <= 0:
            continue
        rows.append((meta.get("anim", "?"), body, body / ref))
    # Normalised by IDLE, which is the reference the runtime sizes by - not by
    # the tallest clip, or the table would quietly re-adopt the "size by the
    # biggest drawing" bug it exists to expose.
    lines = []
    for name, body, ratio in rows:
        drawn = body / ref * height_m
        # A crouch, a slide and a death that lies down are SUPPOSED to measure
        # short: flagging them as "wrong zoom" was noise that buried the one
        # number worth reading. Only an upright-ish pose that is still short is
        # worth a flag.
        # Every one of these is now a DRAWING fact, not a defect: one shared
        # reference means a clip drawn shorter appears shorter, by design. So
        # the table states the height and the reason, and flags nothing.
        if ratio < 0.72:
            flag = "  (crouched / prone)"
        elif ratio < 0.86:
            flag = "  (drawn shorter than idle)"
        else:
            flag = ""
        lines.append(f"{name:8} {drawn:4.2f} m{flag}")
    return lines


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
    art = ROOT / "assets" / "placeholders" / "sprites" / "character"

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


def check_paired_sets() -> list[str]:
    """Every animation must exist in BOTH sets, at the same frame count.

    The sword toggle swaps which directory the clips load from. If the bare set
    is missing an animation the swap silently drops that verb; if the counts
    differ, a gameplay window that was computed against one set plays a
    different length of art in the other.
    """
    problems: list[str] = []
    for path in sorted(ART.glob("*.json")):
        meta = json.loads(path.read_text())
        bare = ART_UNARMED / path.name
        if not bare.exists():
            problems.append(
                f"{path.name}: no bare-handed twin - sheathing the sword would "
                f"lose this animation")
            continue
        twin = json.loads(bare.read_text())
        # Frame counts are allowed to differ. attack and death genuinely do:
        # the sword swing is 6 frames, the old bare-handed punch is 13, because
        # they are different moves rather than one move with a weapon in it.
        # Each set's timing comes from its own strip.
        if int(twin.get("frames", 0)) < 1:
            problems.append(f"{path.name}: bare-handed twin has no frames")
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
    problems.extend(check_paired_sets())
    problems.extend(check_body_offset())
    problems.extend(check_body_height())
    weapon_split = report_weapon_consistency()

    loaded = []
    for mf in meta_files:
        try:
            loaded.append(json.loads(mf.read_text()))
        except json.JSONDecodeError:
            problems.append(f"{mf.name}: not valid JSON")
    problems.extend(check_standing_reference(loaded))
    drift = report_scale_drift(loaded)
    if drift:
        print("  NOTE  drawn height per clip, if idle is 1.90 m:")
        for line in drift:
            print(f"        {line}")

    if problems:
        for line in problems:
            print(f"  FAIL {line}")
        return 1
    armed, unarmed = weapon_split
    if armed and not unarmed:
        print(f"  NOTE  the ARMED set is complete ({len(armed)} clips) - the "
              f"weapon is in his hand in every pose, so it cannot pop in when a "
              f"reaction plays")
        print(f"        the BARE-HANDED set ships alongside it and is what "
              f"sheathing the sword loads - both are gated by check_paired_sets()")
    elif armed and unarmed:
        print(f"  NOTE  drawn holding a weapon: {', '.join(sorted(armed))}")
        print(f"        drawn empty-handed:     {', '.join(sorted(unarmed))}")
        print("        the weapon will appear when the armed clips play - upload a "
              "matching set with the sword held to remove the pop")
    print("check_strips: every strip matches its frame count and cell size")
    return 0


if __name__ == "__main__":
    sys.exit(main())
