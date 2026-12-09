#!/usr/bin/env python3
"""Generate the looping music beds in assets/placeholders/audio/.

Run:  python3 tools/generate_music.py

Standard library only, same approach as generate_audio.py: this writes a WAV
and AudioManager loops it in code (AudioStreamWAV.loop_mode), so there is no
.import file to keep in sync and a fresh clone is silent-but-working.

Two beds, because a chase needs to change gear:

  chase.wav   the run. 90 BPM, A minor pentatonic bass ostinato over a kick.
              A hound on your heels is a rhythm problem, not a melody one.
  menu.wav    the start panel and the end screens. Half the tempo, no kick,
              the same pentatonic so the two beds sit together.
  lord.wav    the boss. The lowest thing in the game: half-time, a tritone
              that the other two beds never touch, and a kick on every beat so
              it feels like a countdown rather than a chase.

Pentatonic on purpose: no seconds or tritones against the sound effects, and no
leading tone, so a loop point cannot land on an unresolved note.
"""

from __future__ import annotations

import math
import os
import struct
import wave

SAMPLE_RATE = 22050
OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "assets", "audio")

# A minor pentatonic, one octave down for the bass.
A2, C3, D3, E3, G3 = 110.00, 130.81, 146.83, 164.81, 196.00
A3, C4, D4, E4, G4 = 220.00, 261.63, 293.66, 329.63, 392.00


def write_wav(name: str, samples: list[float]) -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, name)
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        frames = b"".join(
            struct.pack("<h", max(-32767, min(32767, int(s * 32767))))
            for s in samples
        )
        wf.writeframes(frames)
    print(f"wrote {path} ({len(samples) / SAMPLE_RATE:.2f}s)")


def _envelope(i: int, n: int, attack: float = 0.006, release: float = 0.55) -> float:
    """Short attack, exponential-ish decay. Nothing clicks at the edges."""
    t = i / SAMPLE_RATE
    n_t = n / SAMPLE_RATE
    a = min(1.0, t / attack) if attack > 0.0 else 1.0
    r = math.exp(-3.2 * (t / n_t)) if n_t > 0.0 else 0.0
    tail = min(1.0, (n_t - t) / (n_t * release)) if release > 0.0 else 1.0
    return a * r * max(0.0, tail)


def pluck(freq: float, duration: float, volume: float = 0.3) -> list[float]:
    """A soft struck-string voice: fundamental plus two quiet harmonics."""
    n = int(SAMPLE_RATE * duration)
    out: list[float] = []
    for i in range(n):
        t = i / SAMPLE_RATE
        s = (math.sin(2.0 * math.pi * freq * t)
             + 0.32 * math.sin(4.0 * math.pi * freq * t)
             + 0.12 * math.sin(6.0 * math.pi * freq * t))
        out.append(s * volume * _envelope(i, n))
    return out


def bass(freq: float, duration: float, volume: float = 0.42) -> list[float]:
    """Rounder and longer than pluck: the pulse the run hangs on."""
    n = int(SAMPLE_RATE * duration)
    out: list[float] = []
    for i in range(n):
        t = i / SAMPLE_RATE
        # Slight detune between two sines gives it a little width.
        s = (math.sin(2.0 * math.pi * freq * t)
             + 0.5 * math.sin(2.0 * math.pi * freq * 1.004 * t))
        out.append(s * volume * _envelope(i, n, attack=0.010, release=0.7))
    return out


def kick(duration: float = 0.16, volume: float = 0.5) -> list[float]:
    """Pitch-dropping thump. Software synthesis has no drums, so this is one."""
    n = int(SAMPLE_RATE * duration)
    out: list[float] = []
    phase = 0.0
    for i in range(n):
        frac = i / n
        freq = 120.0 * math.pow(0.35, frac)      # 120 Hz down to ~42 Hz
        phase += 2.0 * math.pi * freq / SAMPLE_RATE
        out.append(math.sin(phase) * volume * _envelope(i, n, attack=0.002, release=0.9))
    return out


def place(track: list[float], at: float, sound: list[float]) -> None:
    """Mix `sound` into `track` starting at `at` seconds, clipping softly."""
    start = int(SAMPLE_RATE * at)
    for i, s in enumerate(sound):
        j = start + i
        if j >= len(track):
            break
        track[j] += s


def normalise(track: list[float], peak: float = 0.82) -> list[float]:
    high = max(abs(s) for s in track) or 1.0
    scale = peak / high
    # Soft clip so the summed voices never square off.
    return [math.tanh(s * scale * 1.15) for s in track]


def chase() -> list[float]:
    """90 BPM: 0.6667 s per beat, 8 beats = 5.333 s = one bar-phrase."""
    bpm = 90.0
    beat = 60.0 / bpm
    bars = 4
    length = bars * 4 * beat
    track = [0.0] * int(SAMPLE_RATE * length)

    # Bass ostinato: A A E G, one note per beat, driving.
    pattern = [A2, A2, E3, G3, A2, A2, C3, D3,
               A2, A2, E3, G3, C3, C3, D3, E3]
    for index, freq in enumerate(pattern):
        place(track, index * beat, bass(freq, beat * 0.95, 0.40))

    # Kick on every beat with a ghost on the off-beat of beats 2 and 4.
    for index in range(bars * 4):
        place(track, index * beat, kick(0.16, 0.46))
        if index % 4 in (1, 3):
            place(track, index * beat + beat * 0.5, kick(0.12, 0.20))

    # A sparse plucked line over the top: the hounds are a murmur, not a tune.
    melody = [(0, A3), (1.5, C4), (3, D4), (4, E4), (5.5, D4), (7, C4),
              (8, A3), (9.5, C4), (11, E4), (12, G4), (13.5, E4), (15, D4)]
    for beat_pos, freq in melody:
        place(track, beat_pos * beat, pluck(freq, beat * 1.6, 0.16))

    return normalise(track)


def menu() -> list[float]:
    """60 BPM, no kick, room to breathe. 8 bars = 32 s."""
    bpm = 60.0
    beat = 60.0 / bpm
    bars = 8
    length = bars * 4 * beat
    track = [0.0] * int(SAMPLE_RATE * length)

    # A slow two-note pulse, then a held fifth underneath it.
    for bar in range(bars):
        root = A2 if bar % 2 == 0 else E3
        fifth = E3 if bar % 2 == 0 else G3
        place(track, bar * 4 * beat, bass(root, 4 * beat, 0.26))
        place(track, bar * 4 * beat + 2 * beat, bass(fifth, 2 * beat, 0.16))

    # Sparse, high, and slow: the melody is the space between the notes.
    notes = [(0, A3), (2, C4), (4, E4), (6, D4),
             (8, C4), (10, A3), (12, G3), (14, E3),
             (16, A3), (18, D4), (20, E4), (22, G4),
             (24, E4), (26, D4), (28, C4), (30, A3)]
    for beat_pos, freq in notes:
        place(track, beat_pos * beat, pluck(freq, beat * 3.0, 0.14))

    return normalise(track, 0.72)


def lord() -> list[float]:
    """72 BPM, half-time, and the only bed with a tritone in it.

    The other two beds stay pentatonic so nothing ever clashes with a sound
    effect. This one has one dissonant interval and keeps returning to it,
    because the Lord is the one thing in the game that is not merely
    dangerous - he is wrong. It is still A-minor-rooted, so it is the same
    piece of music the run has been hearing, gone bad.
    """
    bpm = 72.0
    beat = 60.0 / bpm
    bars = 4
    length = bars * 4 * beat
    track = [0.0] * int(SAMPLE_RATE * length)

    # Tritone above the root: Eb against A. Used nowhere else in the score.
    EB3 = 155.56
    # A low pedal, one note per bar, held: the floor of the room.
    for bar in range(bars):
        place(track, bar * 4 * beat, bass(A2 * 0.5, 4 * beat, 0.46))
        # The dissonance lands on beat 3 of every bar and rings out.
        place(track, bar * 4 * beat + 2 * beat, bass(EB3, 2 * beat, 0.22))

    # A kick on every beat. Not a groove - a countdown.
    for index in range(bars * 4):
        place(track, index * beat, kick(0.20, 0.52))

    # Sparse, very low plucks: two notes a bar, and the tritone again.
    low = [(0, A3), (2, EB3), (4, A3), (6, D4),
           (8, A3), (10, EB3), (12, C4), (14, A3)]
    for beat_pos, freq in low:
        place(track, beat_pos * beat, pluck(freq * 0.5, beat * 1.8, 0.15))

    return normalise(track, 0.80)


def main() -> None:
    write_wav("chase.wav", chase())
    write_wav("menu.wav", menu())
    write_wav("lord.wav", lord())


if __name__ == "__main__":
    main()
