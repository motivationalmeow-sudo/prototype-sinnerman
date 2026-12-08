#!/usr/bin/env python3
"""Check that every asset generator is REPRODUCIBLE.

The backgrounds, the audio and the font atlases in this project are generated
by tools/*.py and then committed. That is a reasonable arrangement - the build
does not depend on a Python environment - but it makes one property essential:

    running the generator again must produce the same bytes.

If it does not, then the committed asset and the generator disagree, and nobody
can tell which one the game is drawn from. It also means the art changes every
time anyone regenerates it, silently, in a diff nobody asked for.

This is not hypothetical. A cliff texture was added seeded with
`random.Random(311 + hash(zone["name"]) % 1000)`, and `hash()` of a string is
randomised per PROCESS in Python 3 - so the texture was different on every run.
Regenerating it twice produced two different files. The check below is what
would have caught that in one second.

It asserts:

  1. no generator seeds a random number generator from `hash()` of a string,
     or from anything else process-dependent (`id()`, `object()`, the clock);
  2. every generator that writes a file calls `random.Random(...)` with an
     explicit seed, or uses a module-level `random.seed(...)`, rather than
     falling back to the interpreter's entropy.

    python3 tools/check_generators.py

Exit code 1 if any generator can produce different bytes from the same inputs.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOLS = ROOT / "tools"

## Generators, in the sense this gate cares about: they write assets.
GENERATORS = ("make_backgrounds.py", "generate_audio.py", "generate_music.py",
              "generate_sprites.py", "import_character_frames.py")

## Calls whose result differs between runs of the same code.
UNSTABLE = (
    (r"\bhash\s*\(", "hash() of a string is randomised per process, so the "
                     "generator produces different bytes every run"),
    (r"\bid\s*\(\s*[A-Za-z_]", "id() is an address and changes between runs"),
    (r"\bobject\s*\(\s*\)", "object() is an address and changes between runs"),
    (r"\btime\s*\(\s*\)", "the clock is not a seed"),
    (r"datetime\.now|time\.time", "the clock is not a seed"),
)


def strip_comments_and_strings(source: str) -> str:
    """Remove comments and string literals.

    The gate must not trip over the very sentence that explains the bug it
    checks for, which is a trap this project has fallen into before: a comment
    containing `get_node("Lip")` once failed the node-path gate.
    """
    out = []
    for line in source.splitlines():
        code = line.split("#", 1)[0]
        code = re.sub(r'"(?:[^"\\]|\\.)*"', '""', code)
        code = re.sub(r"'(?:[^'\\]|\\.)*'", "''", code)
        out.append(code)
    return "\n".join(out)


def main() -> int:
    problems: list[str] = []
    checked = 0
    for name in GENERATORS:
        path = TOOLS / name
        if not path.exists():
            continue
        checked += 1
        code = strip_comments_and_strings(path.read_text())

        for pattern, why in UNSTABLE:
            for m in re.finditer(pattern, code):
                line = code[:m.start()].count("\n") + 1
                problems.append(f"{name}:{line} uses {m.group(0).strip()} - {why}")

        # A generator that draws randomness must pass an explicit seed.
        if re.search(r"\brandom\.(rand|randint|choice|shuffle|random|uniform|"
                     r"gauss|sample)", code):
            seeded = re.search(r"random\.seed\s*\(", code)
            if not seeded:
                problems.append(
                    f"{name} draws from the module-level random generator with "
                    f"no random.seed(...) call, so it is seeded from the "
                    f"interpreter's entropy and produces different bytes each "
                    f"run. Use random.Random(<literal>) instead")

        # Every Random() in a generator must be given a literal or a value
        # derived from one, not called bare.
        for m in re.finditer(r"random\.Random\(\s*\)", code):
            line = code[:m.start()].count("\n") + 1
            problems.append(
                f"{name}:{line} constructs random.Random() with no seed, which "
                f"seeds from the clock")

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1
    print(f"check_generators: {checked} generators, every one seeded "
          f"deterministically")
    return 0


if __name__ == "__main__":
    sys.exit(main())
