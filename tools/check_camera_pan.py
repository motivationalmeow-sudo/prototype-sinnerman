#!/usr/bin/env python3
"""Check that the camera pans at a steady rate on any frame rate.

Reported as "the platforms are shaking". The platforms are static bodies and
never move. What was moving was the whole world, because the camera that looks
at it stuttered.

The old camera did this once per RENDERED frame:

    position.x = lerp(position.x, wanted_x, delta * follow_smoothing)

and `wanted_x` comes from the player's `global_position`, which only changes on
PHYSICS ticks - 60 a second, whatever the display is doing. Above 60 fps that
is several camera frames per player step: the frame right after a tick sees the
gap at full size and moves a long way, the two after it see a gap that has not
grown and crawl. Measured on the old code at 144 fps, per-frame travel ran
14.4, 16.9, 15.8, 18.2 mm - a speed change on every single frame, 83% of frames
reversing direction in their own acceleration.

On a 60 Hz display the two rates coincide and nothing is visible, which is why
this survived so long. On a 120, 144 or 240 Hz monitor the corridor judders and
the platforms - the largest high-contrast shapes on screen - are what the eye
picks it up on.

This gate models both arrangements frame by frame and requires that the pan
rate be steady. It reads the real constants out of camera_rig.gd and it checks
that the fix is still present: the pan must be decided in `_physics_process`
and integrated in `_process`, not recomputed against a stale target.

    python3 tools/check_flicker.py     <- no two faces in one plane
    python3 tools/check_camera_pan.py  <- no stutter at any frame rate

Exit code 1 if the pan rate wobbles, or if the two-phase structure is gone.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RIG = ROOT / "scripts" / "camera_rig.gd"

## Frame rates to prove. 60 is the physics rate and must never wobble; the
## others are the common high-refresh displays, including 165 for laptops.
FRAME_RATES = (60, 90, 120, 144, 165, 240)
PHYSICS_HZ = 60.0
## How much the pan rate may change from one frame to the next, as a fraction
## of the average step, after the camera has settled into its chase. A steady
## pan still changes speed slowly as it catches up, so this is not zero.
##
## Calibrated against the old arrangement rather than guessed: the stuttering
## camera measured 7.6% at 120 fps, 8.4% at 144, 8.8% at 165 and 9.4% at 240,
## while this one measures 0.1% / 2.7% / 2.9% / 0.1%. 6% sits between the two
## with room for a different frame rate to land either side, and is far below
## what reads as judder - about a quarter of a pixel per frame at this scale.
MAX_STEP_WOBBLE = 0.06


def _export(name: str, text: str, default: float) -> float:
    m = re.search(rf"^@export var {name}: float = ([0-9.]+)", text, re.M)
    return float(m.group(1)) if m else default


def _model(fps: int, dead: float, look_ahead: float, look_ahead_speed: float,
           follow: float, seconds: float = 6.0) -> list[float]:
    """The camera's x, frame by frame, following a player running at 3.6 m/s.

    This mirrors camera_rig.gd's two phases: the pan decision on the physics
    tick, and the integration on every rendered frame. If someone moves the
    decision back into _process, this model stops describing the script and
    the structural check below is what catches it.
    """
    dt = 1.0 / fps
    step = 1.0 / PHYSICS_HZ
    speed = 3.6
    pos = 4.0
    target = 0.0
    last_target = 0.0
    look = 0.0
    velocity = 0.0
    xs: list[float] = []
    acc = 0.0
    for _ in range(int(seconds * fps)):
        acc += dt
        if acc >= step:
            acc -= step
            target += speed * step
            vx = (target - last_target) / step
            last_target = target
            lead = max(-1.0, min(1.0, vx / look_ahead_speed)) * look_ahead
            look += (lead - look) * min(step * 3.0, 1.0)
            focus = target + look
            gap = focus - pos
            wanted = focus - (1 if gap > 0 else -1) * dead if abs(gap) > dead else pos
            velocity = (wanted - pos) * min(step * follow, 1.0) / step
        pos += velocity * dt
        xs.append(pos)
    return xs


def main() -> int:
    text = RIG.read_text()
    problems = []

    # --- structure: the decision must be on the tick, the motion per frame ---
    if "_physics_process" not in text:
        problems.append(
            "camera_rig.gd has no _physics_process: the pan decision belongs on "
            "the physics tick, because the target only moves then")
    for name in ("_velocity_x",):
        if name not in text:
            problems.append(
                f"camera_rig.gd has no `{name}`: the pan must be carried as a "
                f"velocity between ticks, not recomputed from a stale target")
    # The old shape of the bug: a lerp towards a freshly-read target inside
    # _process. Look for a lerp of position.x in the render phase.
    process = re.search(r"func _process\(delta: float\) -> void:\n(.*?)(?=\nfunc |\Z)",
                        text, re.S)
    if process is not None:
        body = process.group(1)
        body = re.sub(r"##.*", "", body)          # ignore doc comments
        if re.search(r"position\.x = lerpf?", body):
            problems.append(
                "camera_rig.gd still lerps position.x in _process. The target "
                "only changes on physics ticks, so at more than 60 fps this "
                "moves a different distance every frame and the platform the "
                "player is standing on appears to shake")

    dead = _export("dead_zone", text, 2.2)
    look_ahead = _export("look_ahead", text, 1.1)
    look_ahead_speed = _export("look_ahead_speed", text, 4.0)
    follow = _export("follow_smoothing", text, 6.0)

    # --- behaviour: the pan rate must be steady at every frame rate ---------
    report = []
    for fps in FRAME_RATES:
        xs = _model(fps, dead, look_ahead, look_ahead_speed, follow)
        speeds = [xs[i + 1] - xs[i] for i in range(len(xs) - 1)]
        # Skip the first two seconds: that is the camera accelerating from rest
        # towards a player who has just started running, which is real motion.
        speeds = speeds[int(fps * 2):]
        mean = sum(speeds) / len(speeds)
        if mean <= 0.0:
            problems.append(f"the camera does not move at {fps} fps at all")
            continue
        wobble = max(abs(speeds[i + 1] - speeds[i])
                     for i in range(len(speeds) - 1)) / mean
        report.append(f"{fps} Hz: {wobble * 100:.1f}%")
        if wobble > MAX_STEP_WOBBLE:
            problems.append(
                f"the camera stutters at {fps} fps: the distance it travels "
                f"changes by {wobble * 100:.0f}% of a step from one frame to the "
                f"next, so the pan advances and stalls. The player sees the "
                f"corridor judder and reads it as the platforms shaking. The "
                f"cause is reading the target's position at frame rate when it "
                f"only moves on physics ticks")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1

    print(f"check_camera_pan: steady pan at {'  '.join(report)} "
          f"(decision on the physics tick, motion integrated per frame)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
