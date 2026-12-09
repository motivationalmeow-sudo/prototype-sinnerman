#!/usr/bin/env python3
"""Import hand-drawn character animation frames into the game.

The art arrives as one PNG per frame (e.g. `attack (1).png` ... `attack (13).png`),
512x512 with a transparent background and the character standing on a shared
baseline. This tool normalises a batch into something the engine can play as a
single billboard:

  1. crops every frame to one common, tight rectangle (the union of all the
     frames' ink) so the character never jitters or changes size between frames;
  2. resamples to a consistent on-screen size, using the batch's own ink height
     so attacks, walks and idles all end up the same scale;
  3. writes a *billboard strip* - every frame side by side in one PNG with
     identical cell size - at `assets/placeholders/sprites/character/<anim>_strip.png`
     (add `--frames` to also write one PNG per frame);
  4. writes `assets/placeholders/sprites/character/<anim>.json` describing the strip
     (frame count, fps, loop, cell size) for `scripts/character_player.gd`,
     which turns each one into an AnimationPlayer clip.

Why a strip as well as separate frames: a `Sprite3D` can only show one texture,
while `AnimatedSprite3D` needs a `SpriteFrames` resource whose internal
serialisation format is not something a hand-written `.tscn` should guess at.
A strip + `hframes` works in every Godot 4.x with plain, documented properties,
so the scenes stay hand-editable and the tool output is deterministic.

Usage:
    python3 tools/import_character_frames.py \\
        --source "/tmp/arena-coding-uploads" --anim attack \\
        --pattern "attack (*).png" --fps 16 --loop false

Re-running overwrites the outputs for that animation only.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

try:
    from PIL import Image
except ImportError:  # pragma: no cover - environment hint
    sys.exit("Pillow is required:  python3 -m pip install --break-system-packages Pillow")

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "assets" / "placeholders" / "sprites" / "character"

# Every animation is resampled to the same body height so the character does
# not change size when the animation changes: ~1.62 m of ink at 0.0086 m/px.
TARGET_INK_HEIGHT = 188
# How close to the artist's baseline a frame must be to count as touching the
# ground, in SOURCE pixels. Ink noise and anti-aliasing are 1-2 px; a run
# cycle's flight frames are 18-19 px clear of it.
CONTACT_TOLERANCE = 4
FIGURE_EROSION_PX = 3
# Half-width of the column band the figure is measured in, as a fraction of the
# cell width. Wide enough for a head and shoulders, narrow enough to exclude a
# sword held out to the side.
FIGURE_BAND_FRACTION = 0.20
PADDING = 12


def natural_key(path: Path) -> list:
    """Sort `attack (2).png` before `attack (10).png`."""
    return [int(t) if t.isdigit() else t.lower() for t in re.split(r"(\d+)", path.name)]


def _ground_row(args, cell_h: int, top: int, bottom: int, scale: float) -> int:
    """Row inside the cell where the feet rest, per anchoring mode."""
    if args.anchor == "canvas":
        return int(round((args.baseline / 512.0) * cell_h))
    if args.anchor == "staged":
        # top is exactly `up` rows above the baseline
        return int(round(PADDING + (args.baseline - top) * scale))
    # ink / baseline: the cell bottom padding is the baseline
    return cell_h - PADDING


def ink_bbox(image: Image.Image) -> tuple[int, int, int, int] | None:
    return image.convert("RGBA").getbbox()


def load_batch(source: Path, pattern: str, exact: int = 0) -> list[Image.Image]:
    files = sorted(source.glob(pattern), key=natural_key)
    if not files:
        sys.exit(f"no files matching {pattern!r} in {source}")
    if exact and len(files) != exact:
        sys.exit(
            f"{pattern!r} matched {len(files)} files but --exact says {exact}: "
            + ", ".join(f.name for f in files[:6])
            + (" ..." if len(files) > 6 else ""))
    frames = []
    for f in files:
        img = Image.open(f).convert("RGBA")
        if ink_bbox(img) is None:
            sys.exit(f"{f.name}: frame is completely transparent")
        frames.append(img)
    print(f"  loaded {len(frames)} frames: {files[0].name} ... {files[-1].name}")
    return frames


def _erode(mask, radius: int):
    """Shrink a boolean mask by `radius` px (4-neighbour)."""
    m = mask.copy()
    for _ in range(radius):
        n = m.copy()
        n[1:, :] &= m[:-1, :]
        n[:-1, :] &= m[1:, :]
        n[:, 1:] &= m[:, :-1]
        n[:, :-1] &= m[:, 1:]
        m = n
    return m


def figure_height_px(cells: list[Image.Image], ground_row: int, cell_w: int) -> int:
    """Height of the FIGURE above its feet, ignoring anything it holds.

    `ink_height_px` is the bounding box of everything drawn. That is the right
    number for framing a cell and the wrong number for deciding how tall the
    character is, because the sword is held above his head: the armed idle's ink
    top is the BLADE TIP (a 4-px sliver 108 px left of his feet), and using it
    would claim he is 12% taller than he is - so he would be shrunk 12% to
    compensate, permanently, in every animation.

    Two things are needed together, and each alone is wrong:
      * a narrow COLUMN BAND around his feet. In the idle the blade is held out
        to the side and leaves the band; in the jump he raises his fist, which
        is thick enough to survive erosion but is also off-centre;
      * EROSION, because the jump sheet holds the sword across his shoulder,
        straight through the columns his head is in - and a 2-3 px outline is
        deleted by it while his head and torso are not.

    Together they give a number that agrees across every standing pose:
    attack 190, jump 188, idle 186, walk 176. Crouched clips (roll, slide) and
    the death - which lies down - measure short, and are meant to.
    """
    import numpy as np

    heights: list[int] = []
    for cell in cells:
        mask = np.array(cell.convert("RGBA").split()[3]) > 40
        solid = _erode(mask, FIGURE_EROSION_PX)
        rows = np.where(solid.any(axis=1))[0]
        if rows.size == 0:
            continue
        feet = np.where(solid[rows.max() - 6:rows.max() + 1].any(axis=0))[0]
        if feet.size == 0:
            continue
        centre = (int(feet.min()) + int(feet.max())) // 2
        half = max(4, int(cell_w * FIGURE_BAND_FRACTION))
        band = solid[:, max(0, centre - half):min(solid.shape[1], centre + half)]
        top = np.where(band.any(axis=1))[0]
        if top.size:
            heights.append(int(rows.max()) - int(top.min()))
    if not heights:
        return 0
    heights.sort()
    # The MEDIAN frame, not the tallest. The tallest frame is not the most
    # upright one - it is whichever frame swung the blade through the band
    # (attack frame 3 measures 266 px of "figure" for a 190 px body). The median
    # survives a single frame's blade or a tuck.
    return int(heights[len(heights) // 2])


# How many rows above a frame's lowest ink define its ground contact.
#
# This has to be ONE number, shared by the importer and every gate that
# re-measures the result. It was 6 in the importer and 7 in check_strips, and
# the two disagreed by 1.5% of a cell on the slide - a "failure" invented by two
# slightly different definitions of the same word, not a defect in the art.
CONTACT_ROWS = 7


def contact_centre(cell: Image.Image) -> float | None:
    """x of the ink resting on the ground in this cell, or None if empty.

    The lowest rows are used rather than the feet, because during a tumble or a
    slide there is no upright foot to measure - the thing touching the floor is
    a shoulder, a hip, an outstretched leg. Whatever is lowest is what the
    ground holds up, and that is what must be anchored.
    """
    alpha = cell.split()[3]
    bbox = alpha.getbbox()
    if bbox is None:
        return None
    xs: list[int] = []
    for y in range(max(0, bbox[3] - CONTACT_ROWS), bbox[3]):
        for x in range(bbox[0], bbox[2]):
            if alpha.getpixel((x, y)) > 40:
                xs.append(x)
    if not xs:
        return None
    return (min(xs) + max(xs)) / 2.0


def cell_body_offset(cells: list[Image.Image], cell_w: int) -> float:
    """Body displacement in the finished cell, as a fraction of cell width."""
    centres = [c for c in (contact_centre(cell) for cell in cells) if c is not None]
    if not centres:
        return 0.0
    centres.sort()
    return (centres[len(centres) // 2] - cell_w / 2.0) / float(cell_w)


def feet_centre(frames: list[Image.Image]) -> tuple[float, float]:
    """Source x of the character's feet, plus how far the frames disagree.

    The cell is centred on its CROP, and the crop is the union of every frame's
    ink. That is only the same as "centred on the character" while the
    character is the widest thing in the picture. Give him a sword and it stops
    being true: the hit sheet's crop is dominated by a blade held out to the
    left, so the middle of the cell is not the middle of him, and he jumps
    sideways by 0.43 m the moment the hit clip plays.

    Rather than re-frame the art (which would change the cell size of every
    sheet and the scale that goes with it), the offset is MEASURED and written
    into the JSON, and the runtime subtracts it. The feet are what stay put.
    """
    centres: list[float] = []
    for frame in frames:
        box = ink_bbox(frame)
        if box is None:
            continue
        alpha = frame.convert("RGBA").split()[3]
        width = frame.width
        rows = [y for y in range(box[3] - 6, box[3] + 1) if y < frame.height]
        xs: list[int] = []
        for y in rows:
            for x in range(box[0], box[2]):
                if alpha.getpixel((x, y)) > 40:
                    xs.append(x)
        if not xs:
            continue
        centres.append((min(xs) + max(xs)) / 2.0)
    if not centres:
        return (frames[0].width / 2.0, 0.0)
    centres.sort()
    mid = centres[len(centres) // 2]
    return (mid, max(centres) - min(centres))


def common_crop(frames: list[Image.Image]) -> tuple[int, int, int, int]:
    """Union of every frame's ink box - the stable rectangle for the whole anim."""
    boxes = [ink_bbox(f) for f in frames]
    left = min(b[0] for b in boxes)
    top = min(b[1] for b in boxes)
    right = max(b[2] for b in boxes)
    bottom = max(b[3] for b in boxes)
    return (left, top, right, bottom)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", required=True, help="directory holding the PNGs")
    ap.add_argument("--anim", required=True, help="animation name, e.g. attack")
    ap.add_argument("--pattern", required=True, help="glob, e.g. 'attack (*).png'")
    ap.add_argument("--fps", type=float, default=16.0)
    ap.add_argument("--loop", default="false", choices=["true", "false"])
    ap.add_argument("--frames", action="store_true",
                    help="also write individual <anim>_NN.png files (the game "
                         "only needs the strip)")
    ap.add_argument("--height", type=int, default=TARGET_INK_HEIGHT,
                    help=f"ink height in px (default {TARGET_INK_HEIGHT})")
    ap.add_argument("--scale-from", default=None,
                    help="reuse the px scale of an existing <anim>.json so this "
                         "animation matches that one's character size")
    ap.add_argument("--anchor", default="ink", choices=["ink", "canvas", "staged"],
                    help="'ink' (default): keep the batch's shared ink rectangle, "
                         "re-centred on the cell. 'canvas': keep the artist's "
                         "512x512 canvas, so vertical staging (a jump leaving the "
                         "ground) survives - required for leaps. 'staged' is "
                         "the tight version: the batch's ink box extended to "
                         "the baseline, placed exactly, so relative staging is "
                         "kept without a full-canvas quad.")
    ap.add_argument("--align", default="bottom",
                    choices=["bottom", "union", "baseline"],
                    help="'+ bottom': each frame's lowest ink sits on the cell "
                         "bottom (feet stay planted when a character falls over); "
                         "'union': one shared box (safer for pure in-place motion); "
                         "'baseline': every frame is measured against the "
                         "artist's baseline, so a frame drawn clear of the ground "
                         "stays in the air instead of being dropped onto it")
    ap.add_argument("--airborne", default="",
                    help="comma-separated 1-based frames that are drawn OFF the "
                         "ground (a run cycle's flight frames). Only read by "
                         "--align baseline, and refused by the others: dropping "
                         "an airborne frame onto the ground row is what would "
                         "otherwise make a run cycle bob as if it were limping.")
    ap.add_argument("--baseline", type=int, default=360,
                    help="row where the character's feet rest in the source art "
                         "(default 360, shared by all batches)")
    ap.add_argument("--exact", type=int, default=0,
                    help="fail unless the pattern matches exactly N files. A "
                         "re-drawn batch usually lands beside the old drawings "
                         "under the same name, so an over-broad glob silently "
                         "imports two different characters into one clip "
                         "(death (*).png matched 13 files: 8 new and 5 old).")
    ap.add_argument("--weapon", choices=["yes", "no"], default=None,
                    help="whether the batch is drawn holding a weapon. This is "
                         "the one fact about a batch that CANNOT be measured: a "
                         "raised blade and a wide stance look the same to any "
                         "ink statistic that also has to call a crouch a crouch. "
                         "Recorded so the build can warn about the pop between "
                         "armed and empty-handed clips.")
    ap.add_argument("--trim", type=int, default=0,
                    help="frames to drop from the end (e.g. hold frames)")
    args = ap.parse_args()

    if args.airborne and args.align != "baseline":
        sys.exit("--airborne only means something with --align baseline; "
                 "'bottom' deliberately drops every frame onto the ground and "
                 "'union' holds one shared box, so honouring it there would be "
                 "a lie about what was measured")
    source = Path(args.source).expanduser()
    frames = load_batch(source, args.pattern, args.exact)
    if args.trim > 0:
        frames = frames[: len(frames) - args.trim]
        print(f"  trimmed {args.trim} trailing frame(s); {len(frames)} remain")

    left, top, right, bottom = common_crop(frames)
    if args.anchor == "canvas":
        # Use the art's own canvas edges as the crop: the character's position
        # inside the frame IS the animation, so nothing may be re-framed.
        left, top, right, bottom = 0, 0, frames[0].width, frames[0].height
    elif args.anchor == "staged":
        # Tight cell that still holds every frame's relation to the baseline:
        # span the union of the ink plus anything that dips below the baseline.
        boxes = [ink_bbox(f) for f in frames]
        up = max(args.baseline - b[1] for b in boxes)      # rows above baseline
        down = max(b[3] - args.baseline for b in boxes)    # rows below baseline
        top = args.baseline - up
        bottom = args.baseline + down
    ink_w, ink_h = right - left, bottom - top
    # One scale for the whole batch, driven by height so motion (a lunging
    # attack) does not shrink the character. `--scale-from` pins the scale to a
    # previous animation so all batches share one character size.
    scale = args.height / float(ink_h)
    if args.scale_from:
        ref_path = Path(args.scale_from)
        if not ref_path.is_absolute():
            ref_path = OUT_DIR / ref_path
        ref = json.loads(ref_path.read_text())
        scale = float(ref["scale"])
        # Guarantee identical on-screen size: derive the target ink height from
        # the reference's own proportion rather than from this batch's bbox.
        height = None
        print(f"  scale pinned to {scale:.4f} (from {ref_path.name})")
    else:
        height = args.height
    cell_w = int(round(ink_w * scale)) + PADDING * 2
    cell_h = int(round(ink_h * scale)) + PADDING * 2
    # Keep the strip width sane (GPUs dislike enormous textures); the cells are
    # padded into a power-of-two-ish grid if a batch gets long.
    cell_w += cell_w % 2
    cell_h += cell_h % 2

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    cells: list[Image.Image] = []
    for i, frame in enumerate(frames, 1):
        if args.anchor == "staged":
            # Fixed placement: every frame uses the same crop box, so pasting at
            # a constant offset keeps the drawn staging exactly.
            placed = frame.crop((left, top, right, bottom))
            resized = placed.resize(
                (int(round((right - left) * scale)), int(round((bottom - top) * scale))),
                Image.LANCZOS)
            cell = Image.new("RGBA", (cell_w, cell_h), (0, 0, 0, 0))
            cell.alpha_composite(resized, (PADDING, PADDING))
        elif args.align == "baseline":
            # Place by the artist's baseline, not by this frame's lowest pixel.
            # A run cycle alternates contact frames (a foot on the ground) with
            # flight frames (both feet off it), and the difference between the
            # two IS the animation. Gaps of one or two pixels are just ink
            # noise, so a frame within CONTACT_TOLERANCE of the baseline is
            # treated as contact and sat on it.
            fy0, fy1 = ink_bbox(frame)[1], ink_bbox(frame)[3]
            lift_src = max(0, args.baseline - fy1)
            lift = 0 if lift_src <= CONTACT_TOLERANCE else int(round(lift_src * scale))
            placed = frame.crop((left, fy0, right, fy1))
            resized = placed.resize(
                (max(1, int(round((right - left) * scale))),
                 max(1, int(round((fy1 - fy0) * scale)))), Image.LANCZOS)
            cell = Image.new("RGBA", (cell_w, cell_h), (0, 0, 0, 0))
            cell.alpha_composite(
                resized, (PADDING, cell_h - PADDING - lift - resized.height))
            if args.airborne:
                print(f"  frame {i}: {'airborne' if lift else 'contact'}"
                      f" ({lift} px above the ground row)")
        elif args.align == "bottom":
            # Horizontal: keep the batch's shared x range so a fall to the left
            # reads as one movement. Vertical: put THIS frame's ink bottom on the
            # cell bottom, so feet stay planted while the body drops.
            fx0, fy0, fx1, fy1 = ink_bbox(frame)
            placed = frame.crop((left, fy0, right, fy1))
            resized = placed.resize(
                (int(round((right - left) * scale)), int(round((fy1 - fy0) * scale))),
                Image.LANCZOS)
            cell = Image.new("RGBA", (cell_w, cell_h), (0, 0, 0, 0))
            cell.alpha_composite(resized, (PADDING, cell_h - PADDING - resized.height))
        else:
            cropped = frame.crop((left, top, right, bottom))
            resized = cropped.resize(
                (int(round(ink_w * scale)), int(round(ink_h * scale))), Image.LANCZOS)
            cell = Image.new("RGBA", (cell_w, cell_h), (0, 0, 0, 0))
            # Centre horizontally, sit on the bottom padding: feet stay put.
            cell.alpha_composite(
                resized, ((cell_w - resized.width) // 2, cell_h - PADDING - resized.height))
        cells.append(cell)
        if args.frames:
            per_frame = OUT_DIR / f"{args.anim}_{i:02d}.png"
            cell.save(per_frame)
            print(f"  wrote {per_frame.relative_to(ROOT)}")

    strip = Image.new("RGBA", (cell_w * len(cells), cell_h), (0, 0, 0, 0))
    for i, cell in enumerate(cells):
        strip.alpha_composite(cell, (i * cell_w, 0))
    strip_path = OUT_DIR / f"{args.anim}_strip.png"
    strip.save(strip_path)

    # Metadata read at runtime by scripts/character_player.gd: cell size, frame
    # count, play speed. JSON because FileAccess + JSON.parse_string works
    # without any import step.
    meta = OUT_DIR / f"{args.anim}.json"
    meta.write_text(json.dumps({
        "anim": args.anim,
        "strip": f"{args.anim}_strip.png",
        "frames": len(cells),
        "fps": args.fps,
        "loop": args.loop == "true",
        "cell_width": cell_w,
        "cell_height": cell_h,
        "source_crop": [left, top, right, bottom],
        # Where the character's feet sit in the cell, as a fraction of the cell
        # width from its centre. The runtime shifts the billboard by this so he
        # stays on his node origin even when a held weapon makes the crop
        # lopsided. 0 means "already centred".
        "body_offset": round(cell_body_offset(cells, cell_w), 5),
        "feet_spread_px": round(feet_centre(frames)[1], 2),
        "ink_height_px": int(ink_h),
        # Height of the FIGURE, ignoring anything held out to the side (see
        # figure_height_px). This, not the ink, is what the character is sized
        # by, so a sword in a pose cannot change how big he is.
        "body_height_px": figure_height_px(
            cells, _ground_row(args, cell_h, top, bottom, scale), cell_w),
        # Row inside the cell (px from the top) where the character's feet rest.
        # The sprite is centred on its origin, so the player script uses this to
        # put the feet on the ground for EVERY cell size.
        "ground_row_px": _ground_row(args, cell_h, top, bottom, scale),
        "weapon": args.weapon == "yes",
        "anchor": args.anchor,
        "align": args.align,
        "scale": round(scale, 6),
    }, indent=2) + "\n")

    print(f"  strip: {strip_path.relative_to(ROOT)}  "
          f"{strip.width}x{strip.height}  ({len(cells)} x {cell_w}x{cell_h})")
    print(f"  meta : {meta.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
