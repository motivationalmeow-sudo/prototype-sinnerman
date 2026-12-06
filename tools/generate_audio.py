#!/usr/bin/env python3
"""Generate the tiny WAV sound effects in assets/audio/.

Run:  python3 tools/generate_audio.py
No dependencies (standard library only). Re-run any time to
regenerate the sounds, or replace the WAV files with your own
recordings / Godot-imported audio — AudioManager just loads
res://assets/audio/*.wav by name.
"""
import math
import os
import random
import struct
import wave

SAMPLE_RATE = 22050
OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "assets", "audio")


def write_wav(name, samples):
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
    print(f"wrote {path} ({len(samples)} samples)")


def tone(freq, duration, volume=0.5, decay=True, freq_end=None):
    n = int(SAMPLE_RATE * duration)
    out = []
    for i in range(n):
        t = i / SAMPLE_RATE
        f = freq if freq_end is None else freq + (freq_end - freq) * (i / n)
        env = (1.0 - i / n) if decay else 1.0
        out.append(math.sin(2 * math.pi * f * t) * volume * env)
    return out


def mix(*tracks):
    length = max(len(t) for t in tracks)
    out = [0.0] * length
    for track in tracks:
        for i, s in enumerate(track):
            out[i] += s
    return [max(-1.0, min(1.0, s)) for s in out]


def sequence(notes, note_duration, volume=0.45):
    out = []
    for freq in notes:
        out.extend(tone(freq, note_duration, volume))
    return out


def noise(duration, volume=0.4):
    random.seed(42)
    n = int(SAMPLE_RATE * duration)
    out = []
    last = 0.0
    for i in range(n):
        # Low-pass-ish noise = whoosh.
        white = random.uniform(-1, 1)
        last = last * 0.7 + white * 0.3
        env = math.sin(math.pi * i / n)
        out.append(last * volume * env * 2.0)
    return out


def main():
    # Soul pickup: bright two-note chime.
    write_wav("pickup.wav", sequence([659.25, 880.0], 0.12, 0.45))
    # Heart: warm low chime.
    write_wav("heart.wav", sequence([392.0, 523.25], 0.16, 0.45))
    # Hit: low thud.
    write_wav("hit.wav", tone(110, 0.3, 0.7, freq_end=55))
    # Dash: whoosh.
    write_wav("dash.wav", noise(0.22, 0.5))
    # Portal opens: rising arpeggio.
    write_wav("portal.wav", sequence([523.25, 659.25, 783.99, 1046.5], 0.13, 0.45))
    # Win: major arpeggio + chord tail.
    win = sequence([523.25, 659.25, 783.99, 1046.5], 0.16, 0.45)
    win += mix(tone(523.25, 0.5, 0.3), tone(659.25, 0.5, 0.3), tone(783.99, 0.5, 0.3))
    write_wav("win.wav", win)
    # Lose: descending notes.
    write_wav("lose.wav", sequence([392.0, 329.63, 261.63, 196.0], 0.2, 0.45))
    # UI click.
    write_wav("click.wav", tone(880, 0.07, 0.35))
    # Jump: a short upward blip. Fires on every press, so it is quiet and quick
    # - a jump sound you notice on the tenth jump is a jump sound too loud.
    write_wav("jump.wav", tone(330, 0.10, 0.30, freq_end=520))
    # Land: a soft low thud with the sharp edge filed off.
    write_wav("land.wav", mix(tone(140, 0.09, 0.28, freq_end=90),
                              noise(0.06, 0.10)))


if __name__ == "__main__":
    main()
