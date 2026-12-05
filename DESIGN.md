# SINNERMAN: RUN — Design Doc

## Pitch

A tiny roguelike chase-escape game about the song **“Sinnerman”**
(Nina Simone / traditional spiritual). You are the Sinnerman,
fleeing across a flooded rock shelf while the hounds close in.
You cannot fight. You can only run, hide, and dash — and every
run deals you a new floor.

> *“Oh, Sinnerman, where you gonna run to?”*

## Song → mechanics mapping

| Song verse | Game translation |
|---|---|
| *Run to the rock to hide your face* | Rocks are obstacles that block hounds; breaking line-of-chase behind a rock is your main defensive tool. |
| *Run to the sea* | The arena is a sea-flooded rock shelf; the sea is the border (walls). |
| *Run to the devil* | The hounds are devil-hounds; each touch costs a heart. |
| *Run to the Lord* | The portal (top of the floor) is the escape — it opens only after you gather souls. |
| *Where you gonna run to?* (repeated, accelerating) | Waves of hounds, speeding up the longer the run lasts. The pressure never stops. |
| *Sinnerman, where you gonna run to?* | The whole game: a pure chase. No combat, only movement mastery. |

## Core loop (one floor, ~2–4 minutes)

1. **Dealt:** rocks, souls, and hound spawns are placed procedurally.
2. **Run:** weave between rocks, collect souls, manage dash cooldown.
3. **Pressure:** hound waves arrive; their speed scales with run time.
4. **Open:** at 5 souls the portal opens (audio + message cue).
5. **Escape or die:** touch the portal to win, or lose 3 hearts and die.
6. **Re-deal:** press R — a new floor, new layout, same rules.
   Best souls / fastest escape persist between runs.

## Roguelike elements (tiny scope, on purpose)

- **Procedural floor per run** — rock layout, soul positions, hound
  spawn edges, and per-hound speed variance are all random.
- **Permadeath** — death ends the run; the next run is a new floor.
- **Escalation within a run** — hound speed and spawn rate ramp.
- **Persistent bests** — best souls, fastest escape, wins
  (`user://sinnerman_save.cfg`).
- **No meta-progression yet** — deliberately. First: is the chase fun?

## Controls & feel

- WASD/arrows move; mouse aims; click/Space dashes toward the mouse.
- Dash = speed burst + i-frames (you slip *past* hounds, not through damage).
- Knockback + blink on hit, so damage reads clearly.
- Hounds wobble and separate, so they feel like a pack, not a blob.

## Scope: tiny prototype (this version)

- 1 floor, 1 player, 1 enemy type, 2 pickups (soul, heart), 1 portal.
- Code-drawn / Polygon2D visuals, generated WAV SFX, no textures.
- Godot 4.3, PC first. 1152×648, GL Compatibility renderer.

## Roadmap (in order)

1. **Feel pass:** dash trail, screen shake, hit flash, hound growl SFX.
2. **Hound variety:** a fast “runner” hound and a slow “brute” that
   needs a longer dash gap.
3. **More floors:** after escaping, deal floor 2 with more rocks /
   more souls required. Floor counter in HUD.
4. **Sprite art:** import PNGs in Godot, replace Polygon2D visuals
   (keep polygons as shadows/fallbacks).
5. **Soundtrack:** a simple loop (drums + piano stab, nod to the song)
   via generated audio or imported tracks.
6. **Meta-progression:** unlockable dash upgrade / extra heart
   between runs (roguelike staple) — only if the core chase is fun.
7. **Export:** Windows/Linux/macOS presets, icon, versioning.

## Open questions for the next session

- Should the player get a *shout* (short-range knockback) as a
  last-resort tool, or stay pure-runner?
- Portal at the top every floor, or random edge?
- Co-op / versus later, or stay solo?
