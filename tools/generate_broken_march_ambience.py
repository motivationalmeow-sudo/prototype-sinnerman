#!/usr/bin/env python3
"""Generate a quiet, seamless wind-and-tide bed for the Broken March.

Run: python3 tools/generate_broken_march_ambience.py
Uses only the Python standard library; writes the loop assigned by
 data/campaign/biomes/broken_march.tres.
"""
from __future__ import annotations

import math
import random
import struct
import wave
from pathlib import Path

RATE = 22050
DURATION = 12.0
CONTROL_RATE = 300
OUTPUT = Path(__file__).resolve().parent.parent / "assets/placeholders/audio/broken_march_ambience.wav"


def main() -> None:
    rng = random.Random(306)
    count = int(DURATION * CONTROL_RATE)
    raw = [rng.uniform(-1.0, 1.0) for _ in range(count)]
    # Circular smoothing keeps the noise bed continuous at the loop seam.
    noise = [
        raw[(i - 2) % count] * 0.12 + raw[(i - 1) % count] * 0.23
        + raw[i] * 0.30 + raw[(i + 1) % count] * 0.23
        + raw[(i + 2) % count] * 0.12
        for i in range(count)
    ]
    frames = bytearray()
    for sample_index in range(int(DURATION * RATE)):
        t = sample_index / RATE
        position = (sample_index * CONTROL_RATE / RATE) % count
        left = int(position)
        fraction = position - left
        # Smoothstep interpolation prevents high-frequency clicks between the
        # low-rate wind samples without losing the soft surf-like movement.
        fraction = fraction * fraction * (3.0 - 2.0 * fraction)
        wind = noise[left] * (1.0 - fraction) + noise[(left + 1) % count] * fraction
        swell = 0.72 + 0.28 * math.sin(2.0 * math.pi * t / DURATION)
        low_rumble = (
            0.020 * math.sin(2.0 * math.pi * 43.0 * t + 0.4)
            + 0.012 * math.sin(2.0 * math.pi * 59.0 * t + 2.1)
            + 0.006 * math.sin(2.0 * math.pi * 86.0 * t + 4.0)
        )
        value = max(-0.16, min(0.16, 0.08 * wind * swell + low_rumble))
        frames.extend(struct.pack("<h", int(value * 32767)))
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUTPUT), "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(RATE)
        wav.writeframes(frames)
    print(f"wrote {OUTPUT} ({DURATION:.0f}s, {OUTPUT.stat().st_size:,} bytes)")


if __name__ == "__main__":
    main()
