#!/usr/bin/env python3
"""Generate the tiny WAV sound effects in assets/placeholders/audio/.

Run:  python3 tools/generate_audio.py
No dependencies (standard library only). Re-run any time to
regenerate the sounds, or replace the WAV files with your own
recordings / Godot-imported audio — AudioManager just loads
res://assets/placeholders/audio/*.wav by name.
"""
import math
import os
import random
import struct
import wave

SAMPLE_RATE = 22050
OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "assets", "placeholders", "audio")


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


def clang(duration, volume=0.4, partials=(1.0, 2.76, 5.40)):
    """Steel: inharmonic partials, not a harmonic stack.

    A sword hitting bone is not a note - the partials are deliberately NOT
    whole-number multiples, which is what makes metal read as metal instead of
    as a bell with a tune.
    """
    n = int(SAMPLE_RATE * duration)
    out = []
    for i in range(n):
        t = i / SAMPLE_RATE
        env = math.exp(-t * 26.0)
        value = 0.0
        for k, ratio in enumerate(partials):
            value += math.sin(2 * math.pi * 440.0 * ratio * t) / (k + 1.6)
        out.append(value * volume * env)
    return out


def thump(duration, start, end, volume=0.5):
    """A body hitting the floor: fast downward sweep, dead in a few frames."""
    n = int(SAMPLE_RATE * duration)
    out = []
    for i in range(n):
        t = i / SAMPLE_RATE
        f = start + (end - start) * (i / n)
        env = math.exp(-t * 22.0)
        out.append(math.sin(2 * math.pi * f * t) * volume * env)
    return out


def air(duration, volume=0.4, cutoff=0.55):
    """Band-passed noise: actual AIR, not a rumble.

    noise() smooths with `last * 0.7 + white * 0.3`, which is a heavy low-pass - 
    the leap built on it measured 40 Hz dominant, i.e. a floor rumble, when a
    leap is air moving past you going UP. This keeps far more of the band and
    adds a little pre-emphasis on the top so it reads as motion.
    """
    random.seed(7)
    n = int(SAMPLE_RATE * duration)
    out = []
    last = 0.0
    for i in range(n):
        white = random.uniform(-1, 1)
        last = last * cutoff + white * (1.0 - cutoff)
        env = math.sin(math.pi * i / n)
        # rising through the sound: air you are moving through
        rise = 0.35 + 1.0 * (i / n)
        out.append((last - white * 0.0) * volume * env * rise * 2.4)
    return out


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

    # --- the four sounds the game was missing ---------------------------
    # Every one of these is a moment the player already reacts to; none of them
    # had a voice, which is why a fight that looked right felt thin.

    # Sword lands on a hound. Short and metallic, because it fires several times
    # a second in a crowd - a hit sound that rings is a hit sound that smears.
    write_wav("sword.wav", mix(clang(0.16, 0.34),
                               tone(180, 0.07, 0.30, freq_end=120)))

    # A hound dies. Lower and longer than a hit, so the kill and the blow that
    # landed it are audibly different events.
    write_wav("kill.wav", mix(thump(0.30, 190, 55, 0.52),
                              clang(0.24, 0.16, (1.0, 2.4))))

    # The leap. Air, going UP. This was built on noise(), the roll's own voice,
    # and measured 40 Hz dominant - a floor rumble at the exact moment the
    # character leaves the floor. Band-passed now, with a bright rise, so the
    # two most different verbs in the game do not sound like the same one.
    write_wav("leap.wav", [max(-1.0, min(1.0, v))
                           for v in air(0.26, 0.30, cutoff=0.55)])

    # The Lord arrives. Two low notes a fifth apart, with the second one held:
    # the same pentatonic the music is built from, an octave down, so he sounds
    # like he belongs to this world and not to a different game.
    write_wav("lord.wav", mix(sequence([73.42, 110.0], 0.55, 0.42),
                              thump(1.1, 90, 48, 0.30),
                              clang(0.9, 0.10, (1.0, 2.76))))

    # An altar arming. Quiet, short, and a small step UP - the "you may" before
    # the "you will". It fires when you step in range, so it must not nag.
    write_wav("arm.wav", tone(587.33, 0.09, 0.22, freq_end=659.25))

    # Bite warning: a brief rising rasp that reinforces the hound's existing
    # eye-flare and ground ring. Keep it short and soft; overlapping warnings
    # are throttled by main.gd during pack fights.
    warning = mix(tone(190.0, 0.19, 0.22, freq_end=340.0), noise(0.16, 0.07))
    write_wav("bite_warning.wav", warning)

    # Regional hazard: a short descending metallic ping, different from the
    # hound's rasp. The main scene only plays it near the player and throttles
    # overlapping zone warnings to keep the mix clear.
    hazard_warning = mix(
        tone(470.0, 0.20, 0.17, freq_end=260.0),
        clang(0.17, 0.08, (1.0, 2.76)),
    )
    write_wav("hazard_warning.wav", hazard_warning)


if __name__ == "__main__":
    main()
