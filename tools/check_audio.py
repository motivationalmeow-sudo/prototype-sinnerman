#!/usr/bin/env python3
"""Check that every sound the game asks for exists, and every file is used.

Audio is the one system where a bug is completely silent. A missing WAV does
not throw, warn or fall back to anything: AudioManager skips it (`if not
ResourceLoader.exists(path): continue`) and the moment it was supposed to
underscore simply passes without a sound. The game still runs, still looks
right, and is quietly worse - which is exactly the class of defect that only
ever gets found by playing through with the volume up.

This gate is the stand-in for that playthrough:

  1. every name passed to `audio.play()` / `audio.play_music()` is in
     AudioManager's own tables - a typo is a sound that never plays;
  2. every path in those tables exists on disk and is a real RIFF/WAVE file,
     not a zero-byte placeholder;
  3. every .wav in assets/placeholders/audio is referenced by something, so a generated
     sound cannot be forgotten the way the kill and the sword nearly were;
  4. the moments that carry the run have a sound at all. This is the literal
     list of "the game was silent here" reports: the swing landing, a hound
     dying, the leap, the Lord arriving, an altar arming, the boss's own bed.

    python3 tools/check_audio.py

Exit code 1 on any silent failure.
"""

from __future__ import annotations

import math
import re
import sys
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPTS = ROOT / "scripts"
AUDIO_DIR = ROOT / "assets" / "placeholders" / "audio"
MANAGER = SCRIPTS / "audio_manager.gd"

## The moments that must never be silent, and the cue each one uses.
REQUIRED_CUES = {
    "swing landing on a hound": "sword",
    "a hound dying": "kill",
    "the leap": "leap",
    "the Lord arriving": "lord",
    "an altar arming": "arm",
    "a hound telegraphing its bite": "bite_warning",
    "a nearby regional hazard warning": "hazard_warning",
    "the boss fight": "lord",          # also a music bed, checked below
    "the corridor": "chase",
    "the start panel": "menu",
}


def read_wav(path: Path) -> tuple[list[int], int]:
    import struct
    with wave.open(str(path)) as w:
        n, rate = w.getnframes(), w.getframerate()
        return list(struct.unpack(f"<{n}h", w.readframes(n))), rate


def centroid_hz(data: list[int], rate: int) -> float:
    """Spectral centroid, approximated by zero-crossing rate.

    Not a real FFT: all this gate needs to know is whether a sound is a rumble
    or air, and zero crossings separate those two cleanly for a noisy one-shot.
    """
    crossings = sum(1 for i in range(1, len(data))
                    if (data[i - 1] < 0) != (data[i] < 0))
    return crossings / 2.0 / (len(data) / rate)


def table(text: str, name: str) -> dict[str, str]:
    block = re.search(rf"const {name} := \{{(.*?)\n\}}", text, re.S)
    if block is None:
        return {}
    return {m.group(1): m.group(2)
            for m in re.finditer(r'"(\w+)":\s*"res://([^"]+)"', block.group(1))}


def main() -> int:
    problems: list[str] = []
    manager = MANAGER.read_text()
    sounds = table(manager, "SOUND_PATHS")
    music = table(manager, "MUSIC_PATHS")

    # 1. every cue the game asks for is declared
    all_sources = "\n".join(p.read_text() for p in SCRIPTS.glob("*.gd")
                           if p != MANAGER)
    for m in re.finditer(r'audio\.play(?:_music)?\("(\w+)"\)', all_sources):
        cue = m.group(1)
        if cue not in sounds and cue not in music:
            problems.append(
                f'audio.play("{cue}") is not in AudioManager\'s tables: it is '
                f"skipped silently and the moment passes with no sound")

    # 2. every declared path exists and is real audio
    for kind, cues in (("sound", sounds), ("music", music)):
        for cue, path in cues.items():
            full = ROOT / path
            if not full.exists():
                problems.append(f"{kind} '{cue}' -> {path} does not exist")
                continue
            head = full.read_bytes()[:12]
            if head[:4] != b"RIFF" or head[8:12] != b"WAVE":
                problems.append(f"{kind} '{cue}' -> {path} is not a WAV file")
            if full.stat().st_size < 1000:
                problems.append(f"{kind} '{cue}' -> {path} is "
                                f"{full.stat().st_size} bytes: a placeholder")

    # 3. biome ambience is authored on the biome resource rather than in the
    # AudioManager cue tables, so validate and count its stream explicitly.
    biome_path = ROOT / "data" / "campaign" / "biomes" / "broken_march.tres"
    biome = biome_path.read_text()
    ambient_ext = re.search(
        r'\[ext_resource type="AudioStream" path="res://([^\"]+)" id="(\w+)"\]', biome)
    ambient_ref = re.search(r'ambient_audio = ExtResource\("(\w+)"\)', biome)
    ambient_name = ""
    if ambient_ext is None or ambient_ref is None \
            or ambient_ext.group(2) != ambient_ref.group(1):
        problems.append("Broken March must assign its ambient loop through the biome resource")
    else:
        ambient_path = ambient_ext.group(1)
        ambient_name = ambient_path.rsplit("/", 1)[-1]
        full = ROOT / ambient_path
        if not full.exists() or full.read_bytes()[:4] != b"RIFF":
            problems.append(f"Broken March ambient loop {ambient_path} is missing or not WAV")
        elif full.stat().st_size < 1000:
            problems.append(f"Broken March ambient loop {ambient_path} is only a placeholder")
        else:
            ambient_samples, ambient_rate = read_wav(full)
            duration = len(ambient_samples) / ambient_rate
            rms = math.sqrt(sum(sample * sample for sample in ambient_samples) / len(ambient_samples))
            if not 10.0 <= duration <= 15.0:
                problems.append(f"Broken March ambience is {duration:.1f}s; expected a 10–15s bed")
            if not 300.0 <= rms <= 1800.0:
                problems.append(f"Broken March ambience RMS {rms:.0f} is outside the quiet-bed range")

    # 4. no orphan files
    declared = {p.split("/")[-1] for p in list(sounds.values()) + list(music.values())}
    if ambient_name:
        declared.add(ambient_name)
    for wav in sorted(AUDIO_DIR.glob("*.wav")):
        if wav.name not in declared:
            problems.append(
                f"assets/placeholders/audio/{wav.name} is generated but nothing in "
                f"AudioManager references it - a sound nobody hears")

    # The bite cue must be driven by the actual windup, forwarded through the
    # director, and rate-limited at the main scene so packs do not become noise.
    enemy_source = (SCRIPTS / "enemy.gd").read_text()
    director_source = (SCRIPTS / "wave_director.gd").read_text()
    main_source = (SCRIPTS / "main.gd").read_text()
    if "bite_telegraph_started.emit()" not in enemy_source:
        problems.append("a hound bite windup does not emit its warning cue")
    if "hound.bite_telegraph_started.connect(_on_bite_telegraph_started)" not in director_source:
        problems.append("the wave director does not forward hound warning cues")
    if "director.bite_telegraph_started.connect(_on_bite_telegraph_started)" not in main_source:
        problems.append("main.gd does not listen for forwarded bite warnings")
    if "audio.play(\"bite_warning\")" not in main_source or "< 420" not in main_source:
        problems.append("bite warnings are not played and throttled for pack readability")
    hazard_source = (SCRIPTS / "regional_hazard.gd").read_text()
    if "warning_started.emit(global_position)" not in hazard_source:
        problems.append("regional hazards do not emit a warning at the start of their tell")
    if "hazard.warning_started.connect(_on_regional_hazard_warning)" not in main_source:
        problems.append("main.gd does not listen for regional hazard warnings")
    if "audio.play(\"hazard_warning\")" not in main_source or "12.0" not in main_source or "< 650" not in main_source:
        problems.append("regional warning audio is not proximity-gated and throttled")

    # 5. the moments that carry the run
    for moment, cue in REQUIRED_CUES.items():
        if cue not in sounds and cue not in music:
            problems.append(f"nothing plays for {moment} (expected cue '{cue}')")
        elif f'audio.play("{cue}")' not in all_sources \
                and f'audio.play_music("{cue}")' not in all_sources:
            problems.append(
                f"the cue for {moment} ('{cue}') is declared but no script "
                f"plays it")

    # 5. the leap must not sound like the roll
    centroids = {}
    for cue in ("leap", "dash"):
        path = sounds.get(cue)
        if path is None:
            continue
        data, rate = read_wav(ROOT / path)
        centroids[cue] = centroid_hz(data, rate)
    if "leap" in centroids and "dash" in centroids:
        leap_hz, dash_hz = centroids["leap"], centroids["dash"]
        if leap_hz < 1200:
            problems.append(
                f"the leap's spectral centroid is {leap_hz:.0f} Hz: that is a "
                f"floor rumble, not air going up. The leap must be audibly a "
                f"different verb from the roll")
        if abs(leap_hz - dash_hz) < 400:
            problems.append(
                f"the leap ({leap_hz:.0f} Hz) and the roll ({dash_hz:.0f} Hz) "
                f"are within 400 Hz of each other: the two most different verbs "
                f"in the game sound like the same one")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1
    spread = ""
    if centroids:
        spread = (f"; leap {centroids['leap']:.0f} Hz vs roll "
                  f"{centroids['dash']:.0f} Hz")
    print(f"check_audio: {len(sounds)} effects and {len(music)} beds all exist, "
          f"all used, and every beat of the run has a voice{spread}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
