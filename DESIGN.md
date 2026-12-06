# SINNERMAN: RUN — Design Doc

## Pitch

A tiny roguelike chase-escape game about the song **“Sinnerman”**
(Nina Simone / traditional spiritual). You are the Sinnerman,
fleeing across a flooded rock shelf while the hounds close in.
You cannot fight. You can only run, hide, and dash — and every
run deals you a new floor.

> *“Oh, Sinnerman, where you gonna run to?”*

## Presentation: 2.5D, 3D world + 2D billboards

The game is not 2D with fake depth and not 3D with fake art — it is a
**real 3D stage with 2D characters standing in it**, the *Don't Starve /
Paper Mario* trick:

```
                 camera (tilted 44°, FOV 34°, 14.5 m up)
                                                     \        moonlight, fog, glow, shadows
                            v
  ┌─────────────────── 3D ────────────────────┐
  │ cliff walls (stone-box meshes + moon rims)│
  │  rock shelf (textured 3D plane)           │
  │                                           │
  │   ▮ player.png   ▮ hound.png   ▮ soul.png │  <- camera-facing
  │      Sprite3D billboards (2D PNG art)     │     quads
  │   (cylinder/sphere/capsule colliders)     │
  └───────────────────────────────────────────┘
```

* **Physics is 3D.** `CharacterBody3D` for the Sinnerman and hounds,
  `StaticBody3D` cylinders for rocks, `Area3D` boxes/spheres for pickups
  and the portal. Movement, collisions, line-of-sight blocking and the
  arena walls are ordinary 3D.
* **Art is 2D.** Every visible thing that isn't the shelf is a
  `Sprite3D` with `billboard = 1`: it always faces the camera, so a flat
  PNG reads as a standing figure. `pixel_size` sets its height in metres.
* **Why it works here:** the camera is fixed-pitch and never orbits, so
  billboards never expose their flatness. Depth still matters: hounds
  really are behind rocks, and the painter's-algorithm feel of nearer
  sprites overlapping further ones comes for free from the depth buffer.
* **Small 3D-only touches** sell the depth cheaply: shadow casting from
  the moon light, `OmniLight3D` glows on the Sinnerman's eyes, hound eye
  coals and souls, `CPUParticles3D` smoke on the hounds and mist drifting
  along the north wall, fog, glow/bloom in the environment.
* **Facing:** the hound PNG is drawn facing left, so the script flips
  `flip_h` based on horizontal velocity — that single trick makes a flat
  sprite feel like it is running in a direction.
* **The stage is deliberately small:** 14 × 9.6 m of shelf. With 2D
  billboards the value of a big arena is negative (everything shrinks);
  a stage this size keeps a 1.8 m character ~50 px tall on a 1152×648
  window while still leaving room to dodge.

## Song → mechanics mapping

| Song verse | Game translation |
|---|---|
| *Run to the rock to hide your face* | Rocks are obstacles that block hounds; breaking line-of-chase behind a rock is your main defensive tool. |
| *Run to the sea* | The arena is a sea-flooded rock shelf; the sea is the border (walls). |
| *Run to the devil* | The hounds are devil-hounds; each touch costs a heart. |
| *Run to the Lord* | The portal (top of the floor) is the escape — it opens only after you gather souls. |
| *Where you gonna run to?* (repeated, accelerating) | Waves of hounds, speeding up the longer the run lasts. The pressure never stops. |
| *Sinnerman, where you gonna run to?* | The whole game: a pure chase. No combat, only movement mastery. |

## Framing (why the camera looks like that)

The camera is a fixed diorama view: eye 14.5 m up, pitched 44° down,
34° FOV, slight follow of the player (max ±0.7 m) and a slow idle drift.
That pitch was chosen from a fit search over pitch/height/FOV to
**maximise character size while keeping the whole shelf in frame**:
steeper pitch (the classic 60° "top-down" view) makes billboards
foreshorten badly and shrinks characters by ~40%. The trade is a little
more sky and a little more visible wall — which is exactly the diorama
look we want.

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
- Procedurally generated PNG sprites/textures, generated WAV SFX, no
  third-party assets.
- Godot 4.7, PC first. 1152×648, GL Compatibility renderer.

## Engine & verification

- **Godot 4.7** (built against 4.7.2-stable), GDScript, GL Compatibility.
- `project.godot` declares `config/features=("4.7", "GL Compatibility")`.
- Three offline gates run before every commit:
  `gdlint` (parse/style), `tools/validate_project.py` (structure, paths,
  camera framing) and `tools/check_api.py` (every call and scene property
  checked against the Godot class reference in `tools/godot_api_4_7.json`).
  The API gate exists because a 2D-only method
  (`get_global_mouse_position()`) slipped into `player.gd` during the 2.5D
  port and only surfaced in the editor.
- Aiming a 3D game needs a ray, not a mouse position: `player.gd::_aim_point()`
  casts `Camera3D.project_ray_origin/normal` through the cursor and intersects
  y = 0 directly (typed, no Variant).
- **Transform3D text form is `basis rows..., origin...`** — local axes are the
  columns. Any Python-side reader must not treat the nine numbers as axes; a
  transpose inverts every rotation. `validate_project.py` and
  `preview_level.py` both enforce that the camera actually looks down the
  corridor, because a mis-pitched camera renders an empty frame while the HUD
  still draws, which looks exactly like "the character is not visible".
- Spawn rules: hounds never spawn within 4.5 m of the player
  (`ENEMY_SPAWN_MIN_DISTANCE`), and a run starts with 1.4 s of grace
  (`spawn_grace_time`). Before this, a south-edge spawn could kill you in ~2 s.

## Roadmap (in order)

1. **Feel pass:** dash trail, screen shake, hit flash, hound growl SFX.
2. **Hound variety:** a fast “runner” hound and a slow “brute” that
   needs a longer dash gap.
3. **More floors:** after escaping, deal floor 2 with more rocks /
   more souls required. Floor counter in HUD.
4. **Sprite art:** paint over the generated PNGs (or import your own)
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
