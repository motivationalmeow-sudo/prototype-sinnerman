# SINNERMAN: RUN — Design Doc

## Pitch

A tiny roguelike about the song **“Sinnerman”**
(Nina Simone / traditional spiritual). You are the Sinnerman, crossing a
broken rock shelf while the hounds close in. For a long time the answer was
only *run*. It is not any more: you carry a sword, the hounds die, and the
rooms have to be cleared before the gate at the far end will let you out.
Every run deals a new floor.

> *“Oh, Sinnerman, where you gonna run to?”*

## Story spine: the rope and the tide

The Sinnerman once cut a rope to save himself from a sinking boat, leaving one
passenger to the sea. He has called it survival ever since. The shore remembers
differently. The hounds are the dead closing in; the Lord is the keeper who
makes him face what happened, not a monster whose death erases it.

The run reveals that truth in beats rather than a lore dump:

1. **The opening:** the tide has closed the road behind him; the gate and its
   keeper wait ahead. The player knows there is a past choice, not yet its cost.
2. **The first clear:** a bell sounds beneath the surf.
3. **The second clear:** the rope returns as a physical memory.
4. **The third clear:** he admits he chose to let go.
5. **The gate:** the bell sounds again; the Lord names the difference between
   surviving and abandoning someone.
6. **The ending:** the Sinnerman remembers without asking for easy absolution.
   He enters the dawn carrying the truth, not outrunning it.

The mechanics carry the theme: sheathing the sword is faster but cannot finish
a fight; drawing it means staying and accepting the weight of a choice. Souls
can buy survival or a sharper blade, so the player spends the dead to keep
moving. That is meant to create tension, not to secretly punish either upgrade.

Story is authored in `data/dialogue.json`, keyed by stable conversation IDs.
NPC instances in `scenes/level.tscn` store only their `conversation_id`; event
scripts request catalog entries and pass them to the shared player-paced HUD.
To add or revise dialogue, edit the JSON catalog rather than embedding copy in
GDScript or scene properties. Use a stable dotted ID (`level2.npc_id`) and keep
entries as `{ "speaker": "...", "text": "..." }` objects. Then set the NPC's
`conversation_id` in its scene. Event beats request the ID from
`DialogueCatalog.lines()` or `.text()`; NPCs and event conversations use the
same HUD reader. Run `python3 tools/check_dialogue_catalog.py` after editing;
it validates the schema and every static ID reference. Keep future-level NPCs
on this same ID-based path.

Three optional, non-blocking NPC conversations occupy safe stretches between
arenas, then the Lord and ending sequence. Press E near a figure to listen;
otherwise E retains its shrine-use behavior. Dialogue never starts automatically
during an attack tell. Death repeats the route as a roguelike attempt; the
repeated bell and rope are intentional echoes, not a claim that the protagonist
has forgotten what the player has already learned.

## Campaign authoring foundation

The campaign registry is `data/campaign/campaign.tres`. It references five
`WorldDefinition` resources, each with a `BiomeDefinition` and exactly five
ordered `CampaignStage` resources (four regular stages followed by a boss
stage). These are Godot Resources, so designers can edit IDs, titles, synopsis,
biome colors, fog, ambience assets, stage scenes, boss IDs, flags, and cutscene
references in the Inspector. The bundled five-world/25-stage set is a campaign
outline, not 25 finished gameplay levels: all five stages in the Broken March
have playable Level scenes. The four regular stages share the corridor's
jump-checked foundation but use progressively denser editor-authored pendulum
hazards and distinct transition cutscenes; the fifth scene adds the boss-stage
flow. The other 20 stage scenes remain unassigned and the map marks them as
needing content. Selecting an assigned stage swaps its `Level` scene in the
existing run host, applies its biome profile, and records progression.

`CampaignState` persists completed stage IDs, narrative flags, seen cutscenes,
current stage, and cutscene accessibility preferences in
`user://campaign_progress.cfg`. Finishing the current prototype stage marks its
editor-assigned stage resource complete. The reusable Campaign Map reads the
campaign resource and only unlocks later stages when prerequisites are met.

Cutscenes are `CutsceneDefinition` resources containing ordered
`CutsceneBeat` Resources. Edit speaker, copy, portrait, background, expression,
motion, voice cue, auto-advance, and narrative flags in the Inspector. The
shared `CutscenePlayer` supports Enter/Space to advance, Escape to skip when
allowed, T to cycle text speed, and M to toggle reduced motion. The opening
sequence is wired before the first run and is replayable from its resource
settings; its visuals use placeholder art until replaced by final assets.

Run `python3 tools/check_campaign_content.py` to verify the five-by-five
campaign outline and `python3 tools/check_dialogue_catalog.py` for conversation
IDs. Build one complete world before filling the remaining stage scenes; stage
resources and map support exist, but the new biomes still need authored
geometry, hazards, encounter profiles, boss fights, art, audio, and cutscene
content before the whole campaign is production-ready.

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
| *Run to the Lord* | The gate at the far end is the escape — and it opens only when the last hound of the last wave is dead. You do not buy your way out; you earn it. |
| *Where you gonna run to?* (repeated, accelerating) | Four waves, each longer than the last, arranged on a golden-ratio ramp. The question gets louder, then stops. |
| *Sinnerman, where you gonna run to?* | The answer the game gives back: **you don't.** The last room is the one you stand in. |

## Framing (why the camera looks like that)

The camera is a fixed diorama view: eye 14.5 m up, pitched 44° down,
34° FOV, slight follow of the player (max ±0.7 m) and a slow idle drift.
That pitch was chosen from a fit search over pitch/height/FOV to
**maximise character size while keeping the whole shelf in frame**:
steeper pitch (the classic 60° "top-down" view) makes billboards
foreshorten badly and shrinks characters by ~40%. The trade is a little
more sky and a little more visible wall — which is exactly the diorama
look we want.

## Core loop (one floor, ~2.5–3 minutes)

1. **Dealt:** the corridor is fixed; rocks, soul spots and hearts are shuffled.
2. **Walk:** cross a broken corridor, collect what is on the way.
3. **Fight:** enter a room and a wave arrives — all of it, from the far side,
   at once. Kill it with the sword, or run and come back for the ones that
   chased you.
4. **Sheathe:** `X` puts the sword away for 1.10× speed at the cost of every
   kill. The corridor is the obvious place for it - the bonus is worth having
   when there is ground to cover, and worthless in a room where the wave has to
   die. It is not a way to skip combat: sheathed, a swing still connects but
   nothing dies, so the gate stays shut until he draws.
5. **Choose:** between rooms, a shrine sells one thing — a heart now (3 souls)
   or a blade that kills a hound in one swing instead of two (6 souls). Never
   both. One sharpen step, not a ladder: at 2 damage every hound is already a
   single swing, so a second step would cost six souls and change nothing.
6. **Repeat** three times, each room longer than the last.
7. **Summon:** the last hound of the last wave dies and the gate LIGHTS but does
   not open — it is holding something. Walk into it and the Lord comes out.
8. **Open:** he dies and *that* opens the gate. You walk out.
9. **Re-deal:** press R — new rocks, new souls, same rooms.
   Best souls / fastest escape persist between runs.

## The vertical slice: four rooms and a golden-ratio spine

This is the design centre of the current build, and it is checked in code, not
just asserted here.

| Room | Wave | Hounds | Target length |
|---|---|---|---|
| 1 | The Threshold | 2 (none swift) | 16 s |
| 2 | The Crossing | 3 (1 swift) | 22 s |
| 3 | The Narrowing | 4 (2 swift) | 31 s |
| 4 | The Gate | 6 (3 swift) | 43 s |

* **Length is a geometric ramp at 1.386×**, not at φ — and the difference is
  the whole point. For four equal-ratio stages the climax sits at
  `(1 + r + r²) / (1 + r + r² + r³)` of the total, which equals the golden
  section only when `r = 1.3858`. Writing 20/25/32/40 and calling it "φ apart,
  climax at 61.8%" was wrong twice over; the numbers now follow from the
  constraint rather than from a guess.
* **The climax is at 61.8%.** The last room begins at the golden section of the
  level's length, so the peak of the pressure curve and the position of the
  goal are the *same moment*. The gate is the release, not an epilogue.
* **The corridor is the valley.** No hounds spawn between rooms. Without that
  rest, four rising lengths would be one unbroken climb, and a curve with no
  valley has nothing to climb out of.
* **Swift hounds are seasoning.** They run 22% faster than the player, so they
  cannot be outrun — they exist to make the sword mandatory rather than
  optional. They arrive with wave 2 (never wave 1) and never fill a whole wave;
  an all-swift wave is a damage race, not a fight.
* **The wave arrives at once**, from the far side of the room. An earlier
  draft trickled hounds in over the target length, which made those lengths
  decorative: a wave could not end before its own timer did, so the dramatic
  time was set by a clock instead of by play. Placing the whole group up front
  means a good player is genuinely faster, and the pacing lives in the hounds'
  approach and bite cycle where it can be felt.
* **`tools/check_waves.py`** parses `WAVES` out of `wave_director.gd` and fails
  on any of the above. A design rule that nothing checks is a sentence in a
  comment — this project has paid for that lesson more than once.

## Roguelike elements (tiny scope, on purpose)

- **Procedural floor per run** — rock layout, soul and heart positions and
  per-hound speed variance are all random. The *corridor* is authored (it is
  the jump course, and it has to be the same one every time so it can be
  learned); the arrangement on it is not.
- **Permadeath** — death ends the run; the next run is a new floor.
- **Escalation within a run** — four fixed waves on a φ ramp, plus a build
  choice at each shrine that only ever gets partly spent.
- **Persistent bests** — best souls, fastest escape, wins
  (`user://sinnerman_save.cfg`).
- **No meta-progression yet** — deliberately. First: is the chase fun?

## Controls & feel

- A/D or arrows move; Space jumps; G leaps; E takes what an armed altar
  offers; **right click rolls**, and Shift is
  the same roll on the keyboard; **left click swings**, F does the same; **the
  mouse wheel draws or sheathes the sword**, X does the same; **hold Q to
  guard**. **Esc pauses** - which is not decoration: before it existed the only
  way out of a running game was the window manager, and R threw the run away
  instantly and silently. Pausing stops the player mid-arc rather than dropping
  him, holds the cooldowns, freezes the hounds and the audio in place, and
  freezes the run clock. R from the pause card is the honest way to abandon a
  run. R also restarts directly.
- **Aim is his facing, not the cursor.** In profile there is no ground plane to
  raycast onto, so every verb goes the way he is looking.
- **The roll is a burst, not a faster run.** 15.5 m/s for 0.20 s = 3.10 m,
  3.5x the running pace, on a 1.7 s cooldown and a 3-charge meter that refills
  one roll per 0.7 s after a 0.35 s delay. Every one of those numbers is load
  bearing: at a 1.1 s cooldown the dash returned before a hound's 1.4 s bite
  cycle finished, so no bite was undodgeable and spamming it beat running
  outright (6.42 m/s sustained). i-frames cover **half** the roll (0.10 s), not
  all of it - the whole-move window made the fastest movement and the only safe
  moment the same thing, which is the definition of too powerful.
- **The roll and the dash are one verb.** `dash_style` is Roll: 15.5 m/s for
  0.2 s = 3.10 m, 3.5x the running pace, with i-frames through the whole
  window. You slip *past* hounds, not through damage.
- **The play plane puts the BOOTS on the slab's near edge, not the node.** A
  `billboard = 1` sprite leans back with the camera, so the character's boots
  sit `ground·sin(8°)` = 0.140 m *behind* his node and his head the same amount
  in front. The node therefore stands 0.140 m in front of the slab's front face
  (`PLAY_Z` = 1.04), which lands the boots exactly on the face: level with the
  near edge on screen, in front of the wall, nothing drawn over them.
  `check_visibility.py` fails on all three neighbours — boots sunk below the
  near edge, boots behind the wall, or slab drawn over him.
- **The play plane is derived from the slab, never typed in.** Actors stand
  `FLOOR_Z + VISUAL_OFFSET_Z + SLAB_SIZE_Z/2 + ACTOR_CLEARANCE_Z` = **1.20 m**,
  i.e. 0.30 m in front of the floor's front face. Two reasons, both learned by
  losing the character's feet: an 8° downward camera draws any slab in front of
  him over his boots, and a `billboard = 1` sprite stands perpendicular to the
  camera, so his boots hang a further `half·sin(8°)` = 0.156 m toward it.
  `level.gd` owns the number; `player.gd` reads it.
- **A sheet loops only if the art says so.** `loop` in each strip's JSON is the
  only authority: idle / walk / run wrap, everything else (jump, roll, slide,
  swing, flinch, death) plays once and stops on its last drawing. The jump is
  one drawn arc - coil, rise, hang, apex, fall - so it is held, not wrapped.
- **The guard is held, and it breaks.** Hold Q: he plants, shuffles at 45% pace,
  and the first bite costs nothing but ends the guard and starts a 2.2 s
  cooldown. A guard is a saved heart, not a stance to live in.
- Knockback + blink on hit, so damage reads clearly.
- Hounds wobble and separate, so they feel like a pack, not a blob.
- **Every hound telegraphs**: a crouch and flaring eyes for 0.45 s before the
  bite. Hitting it during that window cancels the bite. That single rule is what
  turns "stand and fight" from a gamble into a decision.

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
- Spawn rules: hounds are placed on the far side of the room from the player,
  never inside a ledge and never over a gap — `wave_director.gd::_spawn_point`
  walks the spawn back toward the arena centre until `level.is_solid_at()`
  says there is floor, then stands the hound on `level.ground_height_at()`.
  The first version hard-coded y = 0.4 and dropped half the wave inside
  blocks or into pits. A run also starts with 1.4 s of grace
  (`spawn_grace_time`).
- **A wave can never be unclearable.** The liveness count is read from the
  scene each frame rather than kept by tallying death signals: a hound that
  falls out of the world frees itself *without* emitting `died`, and a
  signal-only count would sit at one forever — a gate that never opens, in a
  level that can never be finished.

## Roadmap (in order)

1. **Playtest the story and combat in-engine.** The rope-and-tide arc now runs
   from the opening through the room memories, the Lord's accusation, and a
   player-paced ending. Verify that players can read each beat without missing
   attacks, and that the ending dialogue advances cleanly to the result panel.
2. **Polish the first run.** Correct controls and onboarding before expanding
   content. In particular, validate both movement pace modes and update the
   in-game control legend and docs together when bindings change.
3. **Deepen encounters only where tests show a need.** The hounds, shrines, and
   Lord already form a complete loop. A distinct enemy role or a more varied
   boss phase should add a new decision, not just more health or speed.
4. **Presentation pass.** Stage the ending with character performance, camera,
   lighting, and sound; then ensure accessibility settings preserve important
   tells and dialogue readability.
5. **Release readiness.** Clear the project-wide lint/runtime gates, test on
   supported hardware and input devices, then version and package the build.

Do not add meta-progression or more floors until playtests show the current
combat and story loop is compelling enough to support them.

## Open questions for the next session

- Does the shrine belong *before* the room it prepares you for (current) or
  *after* it, as a reward? Before makes it a plan; after makes it a payout.
- Three hearts and a 3/6-soul price ladder is one dial. If playtests say the
  fight is too punishing, cheapening the mend is a smaller change than
  weakening the hounds.
- Co-op / versus later, or stay solo?
