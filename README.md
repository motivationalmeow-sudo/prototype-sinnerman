# SINNERMAN: RUN

A tiny **2.5D roguelike combat prototype** inspired by the song
*"Sinnerman"* — *“Oh, Sinnerman, where you gonna run to?”*

You are the Sinnerman, and this time you turn around. The corridor is
four rooms; each one holds a wave of hounds, and the last of them falling
LIGHTS the gate at the far end. It does not open: something is holding it.
Stand in it and the Lord comes out, and killing him is what gets you out.
Souls are what a kill pays, and souls buy you the next room. Die, and a new
floor is dealt. That is the roguelike.

The run is also a story: a bell beneath the surf, a rope burned through the
Sinnerman's hands, and the choice he made when someone needed him to pull. The
rooms reveal what happened; three shore-echoes can be questioned with E, and
the Lord makes him answer for it. The sword is part of that choice: sheathed,
he can run faster but cannot finish a fight; drawn, he has to stay and face what
is coming.

**2.5D** here means what it says: the world is a real 3D scene — a
raised sea-rock shelf with stone walls, moonlight, fog and a tilted
camera — and every *character, rock, soul and portal is a 2D PNG
billboard* standing in it. Physics and the camera are 3D; the art is 2D.

![SINNERMAN: RUN](preview/level_screens.png)

---

## Quick start (Godot editor)

1. Install **Godot 4.7** (built and tested against 4.7.2-stable) from
   <https://godotengine.org/download>
2. Godot → **Import…** → select this folder's `project.godot`
3. Press **F5** (Run Project). Main scene: `scenes/main.tscn`.

No export templates or addons needed to play in the editor.

### Export a PC build

1. **Project → Export… → Add… → Windows Desktop** (or Linux/macOS)
2. Set the export path (e.g. `build/sinnerman.exe`)
3. Install the matching export templates when prompted, then **Export Project**

A starter `export_presets.cfg` is included.

---

## How to play

The combat verbs are distinct actions, each with its own animation and purpose:

| Input | Verb | What it does |
|---|---|---|
| **Right click / Shift** | **Roll (dash)** | Travels 3.10 m over 0.20 s; half the dash window has i-frames. Three charges recharge over time. |
| **G** | **Leap** | 0.55 s, 2.6 m. Vaults and staggers a nearby hound. |
| **Hold Q** | **Brace** | Guards against one bite, then breaks and goes on cooldown. Moves at 45% pace while held. |
| **Left click / F** | **Attack** | 1.9 m reach. Two unupgraded hits kill a standard hound; the first staggers it. |
| **X / mouse wheel** | **Draw / sheathe** | Sheathed movement is 1.10× faster, but attacks cannot kill. Drawing restores full damage. |
| **E** | **Speak / use** | Talks to a nearby story character; otherwise buys the selected shrine altar. |

| Input | Action |
|---|---|
| **A / D** (or ← / →) | Move along the corridor |
| **Space** | Jump |
| **Hold Ctrl** | Toggle between walk and run pace; movement settings choose which pace is the default. |
| **Esc** | Pause / resume |
| **R** | Restart the run |
| **Enter** | Start from the title screen; advance the ending dialogue with Enter or Space |
| **Gamepad** | Left stick move · A jump/accept · B dash · X attack · Y interact · LB leap · RB brace · LT run · RT draw/sheathe · Start pause |

The run settings include **Story assist**, which slows hound approaches and extends
bite telegraphs for a more forgiving combat pace without changing campaign rewards. An
optional first-run combat tip explains the enemy's eye-flare tell and defensive response.
Bite windups and nearby timed biome hazards now pair their visual tells with distinct,
rate-limited sound cues. Controller vibration on impacts and kills can be toggled in
accessibility settings.
Keyboard bindings can be changed in **Settings & accessibility**: choose an action,
then press an unused key. Escape cancels a pending rebind; a key already assigned to
another action is rejected. Defaults remain in effect until a custom binding is saved.

Story dialogue is editable in `data/dialogue.json`. Conversation IDs connect
level NPCs and game events to the shared dialogue UI; add future NPC text there
and assign its ID in the level scene. See `DESIGN.md` for the authoring pattern.

The editor-authored campaign outline lives in `data/campaign/campaign.tres`:
five biome resources, each with four stages and a boss stage. All 25 stages are
playable. Campaign play has a persistent ARPG character loop: hound kills and
stage clears grant XP; each level grants a point to spend on Might, Vitality,
or Agility before the next run. Might improves sword damage, Vitality adds
hearts, and Agility adds dash charges. Hounds can drop gear; each Lord guarantees
rare equipment. New finds are saved in the reliquary and auto-equip when they
improve a slot. Character level, attributes, and gear persist across deaths and
worlds. Direct Godot test-stage runs do not grant or save campaign XP or loot.
Each stage has
its own authored platform route (22–28 platforms),
hazard arrangement, and stage scene. The five worlds have distinct palettes and
environmental dressing, plus signature traversal mechanics: Broken March's
pendulums, Pale Frost's slick ice, Ashen Waste's timed ember vents, Verdant
Ruin's warning thorns, and Starless Deep's tidal surges. Route silhouettes and
traversal rhythms differ stage to stage; stone causeways keep the routes joined.
Every numbered level scene instances an editable world set-piece scene under
`scenes/worlds/` (for example, frost crystals or drowned beacon rings), while
its own floor route remains in `scenes/levels/levelNN.tscn`. World/biome/stage
and visual-novel beat Resources are edited in Godot's Inspector.

### Test any campaign stage directly in Godot

1. Open `scenes/main.tscn` and select the root `Main` node.
2. In the Inspector's **Godot Test Runner** group, assign any of the 25
   `CampaignStage` resources from `data/campaign/stages/` to `test_stage`.
3. Optionally enable **test_invincible** on Main to ignore all damage during
   the test run. This flag has no effect unless `test_stage` is assigned.
4. Run the project (F6/F5). The selected stage starts immediately, regardless
   of unlock state or saved progress.
5. Complete its route to reach a replayable test-results panel; use **Restart**
   to test the same stage again. Clear `test_stage` to restore normal campaign
   flow.

Test mode skips story cutscenes and does not record stage completion, campaign
medals, wins, best times, or resume position. Cutscenes can still be previewed
from the campaign map's replay list.

Cleared stages
record their best time, clean-wave record, and whether a no-hit run has ever
been achieved; the campaign map marks each clear as CLEARED, CLEAN, or PERFECT.
The first intro cutscene, replay controls, persistent campaign flags, save state, and cutscene
text-speed/reduced-motion settings are wired. See `DESIGN.md` and run
`python3 tools/check_campaign_content.py` to validate the campaign outline.

Aim is his facing, not the cursor. In profile there is no ground plane to
raycast onto, so dash, leap and attack all go the way he is looking.

**The smite is now carried by the drawing.** The swing sheet is hand-drawn in
profile — six frames: two of wind-up, the arc, two of follow-through, then the
recover. It is the first batch of the real character art to be imported, and it
is drawn facing **right**, like every other strip, so `_set_facing()` mirrors it
when he turns.

Three numbers had to move with it, and `tools/check_smite.py` now holds all
three:

- **The strike lands on frame 3**, where the blade actually sweeps — not at a
  fixed 42% of the clip, which was tuned against the old 13-frame placeholder
  and landed a full frame late on this one.
- **The spark fires with the strike**, not on the button press. With the swing
  on screen, a flash at the top of the wind-up reads as two separate events a
  third of a second apart. The `SmiteArc` burst stays, but it is now the moment
  of contact rather than a stand-in for direction.
- **The drawn reach matches the hitbox.** Measured off the strip, the blade
  reaches 1.80 m and `attack_reach` is 1.9 m — close enough that the tip lands
  on a hound standing at exactly the edge of range. The gate fails if the two
  ever describe different weapons.

The importer pins one scale for every batch, so the swing was imported with
`--scale-from idle.json` at 13 fps: six frames at 13 fps is 0.46 s, matching the
0.45 s attack cooldown, so the swing finishes just as the next one becomes
available.

**The death.** Eight frames at 11 fps (0.73 s): he reels, folds, hits the shelf,
and the sword leaves his hand and stands up in it. The death panel waits
`death_panel_delay` (0.95 s) — longer than the clip on purpose, so the sword
lands in view instead of behind a menu. `check_strips.py` compares those two
numbers and fails if the panel would cover the fall.

**The sword is a choice, not a state you are stuck in.** `X` draws or sheathes
it. Sheathed he moves 1.10× faster — 4.84 m/s against a swift hound's 3.48, so
it buys distance and a better start — but a swing is an empty hand: it still
connects and the hound still flinches, it just never dies. Drawn he kills, at
full weight. The art swaps with the state: `assets/placeholders/sprites/character/` is armed,
`assets/placeholders/sprites/character_unarmed/` is bare, and the clip set is reloaded rather
than a pose being guessed at. Both sets are gated (`check_paired_sets`), and
`check_sword_toggle.py` proves the key reaches the state, the art swaps, the kill
is gated, and the bonus stays a head start rather than immunity.

**The art gap is closed.** The whole moveset is drawn with the sword in hand, so
the weapon can no longer pop in when a reaction plays. `check_strips.py` still
reports the state rather than assuming it, because a new batch could arrive
empty-handed and the pop would come back:

```
NOTE  every clip is armed (attack, death, hit, idle, jump, roll, run, slide,
      walk) - the weapon is in his hand in every pose
```

Which clips hold one is recorded at import (`--weapon yes/no`) rather than
inferred: the armed idle and the walking stride are too close in any ink
statistic that also has to call a crouched roll a crouch.

**The character is sized by his figure, not by the ink, from ONE reference.**
`body_height_px` is measured on a narrow column band around his feet, on an
eroded mask — the band excludes a blade held out to the side, the erosion
deletes one held across his shoulder. Sizing by ink would have made him 12%
shorter the moment the armed idle arrived. The height is read once at startup
and latched, and **every** clip is sized from that same number — one reference,
no per-clip correction. A batch drawn at a different zoom then appears at that
zoom, which is what it was drawn at: idle 1.90 m, walk 1.80 m, run 1.58 m.

**The flinch is the first clip that needed a measured anchor.** A cell is
centred on its crop, and the crop is the union of every frame's ink — fine
while the character is the widest thing in the picture, wrong the moment he
holds a blade out to one side. The flinch art carries the sword across to the
screen-left, and framing him on that crop would have put his body 0.43 m right
of the node origin, so he would snap sideways the instant a hound bit him. The
importer measures where his feet actually sit in the finished cell and writes
it to the JSON as `body_offset`; the runtime shifts the billboard by that much,
so his feet stay on the origin no matter what he is holding.
`check_strips.py` re-measures every strip against its `body_offset` and fails
on a missing or stale value — an older sheet with no key would otherwise
re-introduce the snap silently.

Walk and run swap by themselves from actual speed (run engages at 62% of
top speed, drops below 52%); hit and death play on their own. The four
bars under the top bar are the cooldowns, labelled with their keys.

**Why four moves and not one.** Each answers a different failure. A hound
that is *behind* you is answered by the dash. A hound *on top of you* is
answered by the leap, which is the only move that also staggers it. A hit
you cannot dodge is answered by the brace, which spends the hit instead of
a heart. A hound in front of you is answered by the smite — and only the
smite actually wins ground.

**Goal:** survive **four waves** and then the thing behind the gate. Each wave
arrives all at once from the far side of its room; the last hound's death
LIGHTS the gate but does not open it — standing in it calls out the Lord, and
only his death opens the way out. Souls no longer open anything — they are what
a kill pays and what the shrine spends.

**The shrine.** Three shrines stand in the corridor, one before each arena.
Each holds **two altars**, and you buy by walking into one — there is no
interact key, because a fifth verb on a shared key is exactly the "one
control doing two things" defect this project has already fixed twice.

| Altar | Cost | Buys |
|---|---|---|
| **Mend** (green) | 3 souls | One heart back, now. |
| **Sharpen** (amber) | 6 souls | Sword damage 1 → 2: a hound dies in **one** swing instead of two, for the rest of the run. |

One purchase per shrine, so never both. A hound pays **one soul**, a wave
pays four to six, and the route's pickups pay a few more. Mend buys you the
*next* room; Sharpen buys you the *last* one. That is the same
present-versus-future pull the golden-ratio ramp is made of, decided by
which way you step. Refused purchases (empty purse, full health, blade
already at its limit) leave the shrine unspent, so a player can walk away,
collect the difference, and come back.

- 3 hearts. Each bite costs one. No hearts = permadeath, new floor.
- A hound **telegraphs before it bites**: it crouches and its eyes flare
  for 0.45 s. Hitting it in that window cancels the bite, which is what
  makes standing your ground a choice instead of a gamble.
- Swift hounds (red eyes, 22% faster than you) cannot be outrun. They are
  the reason the sword exists.
- Best souls / fastest escape / runs / wins persist in
  `user://sinnerman_save.cfg`.

---

## What's in the repo

```
project.godot            Godot 4.7 project (GL Compatibility, 1152x648)
scenes/
  main.tscn              3D world: camera rig, lights, fog, rock shelf,
                         cliff walls, mist, HUD, vignette, spawn containers
  foreground_frame.tscn  upper hanging rock and lower rubble screen-edge frame
  player.tscn            CharacterBody3D + Sprite3D billboard + dash trail
  enemy.tscn             Hound: CharacterBody3D + billboard + eye light + smoke
  shrine.tscn            Two Area3D altars + ankh billboards + Label3D prices
  rock.tscn              Cylinder collision + boulder billboard (random art)
  pickup.tscn            Area3D + soul/heart billboard + halo + ground glow
  exit_portal.tscn       Area3D + portal billboard (closed/open) + Label3D
scripts/
  main.gd                game states, run lifecycle, souls, save file
  wave_director.gd       the four arenas, their waves, and the golden-ratio arc
  shrine.gd              the two altars between rooms: mend or sharpen
  player.gd              movement, mouse-aimed dash, i-frames, knockback
  player_presentation.gd which drawing is on screen, and playing it
  block_reporter.gd      names the collider that stopped him, on screen
  enemy.gd               chase AI, bite telegraph, hit points, death, billboard
  camera_rig.gd          framed diorama camera: drift, follow, shake
  rock.gd                per-rock random size/height/art/tint
  pickup.gd              bob/spin/pulse billboard, collection
  exit_portal.gd         the gate: shut until the last wave, then the win trigger
  hud.gd                 all HUD/menus built in code
  audio_manager.gd       generated SFX, loaded by name
assets/
  sprites/*.png          2D billboards (player, hound, rocks, soul, heart,
                         portal closed/open, ankh)
  textures/*.png         ground, sea, cliff, cliff cap, smoke, soft dot,
                         vignette
  audio/*.wav            10 generated sound effects + 2 looping music beds
tools/
  generate_sprites.py    regenerates every PNG billboard/texture
  generate_audio.py      regenerates every sound-effect WAV
  generate_music.py      regenerates the two music beds
  preview_level.py       offline 12-screen composition render with scene dressing
  make_backgrounds.py    regenerates the background placeholder plates
  check_level.py         proves every gap is jumpable
  check_lighting.py      keeps decor out of the pickups' halo range
  check_visibility.py    proves no floor is drawn in front of the player
  check_foreground_frame.py keeps edge fillers out of the player/platform band
  check_waves.py         the wave curve rises, peaks last, and fits the arc
  check_strips.py        strip PNGs vs frame counts and cell sizes
  check_bindings.py      one key per action, one owner for the keyboard
  check_interact.py      walking arms an altar; only a press buys
  check_ending.py        the gate summons the Lord; only his death opens it
  check_dialogue_catalog.py editable JSON schema and every static conversation ID
  check_story_arc.py     story beats stay catalog-driven and event-wired
  check_story_npcs.py    NPC placement, ID lookup, E/shrine routing and dialogue lifecycle
  check_landmarks.py     four zones, each with a silhouette you can see
  check_boss.py          the Lord can be stood in front of and punished
  check_audio.py         every cue exists, is used, and every beat has a voice
  check_enemies.py       hounds spawn far, keep their footing, chase
  check_billboards.py    every flip_h sign matches its own sheet
  check_draw_order.py    nothing in the world draws over the player
  check_facing.py        the billboard turns to face the way he walks
  check_audio.py         every sound exists, is used, and is connected
  check_smite.py         the strike shows, and follows the swing
  check_level_scene.py   the level scene still describes a jumpable corridor
  level_scene.py         shared reader for level.tscn (used by three gates)
  build_level_scene.py   wrote level.tscn from the old const arrays, once
  check_jump.py          simulates the jump using player.gd's own branch order
  smoke_animation.gd     headless check that clips drive the sprite
  smoke_run.gd           headless check that a whole run can be FINISHED
  check_run_harness.py   keeps smoke_run.gd honest (see "A run is played")
  validate_project.py    static validator (see below)
preview/level_screens.png  the twelve screens, rendered from level.tscn
```

---

## Editing the look (all in Godot)

Everything is data in scenes, no code changes needed for art passes:

* **Camera** — `Main/CameraRig/Camera3D`: pitch (currently 44° down),
  FOV 34°, eye height 14.5 m. `CameraRig` exports follow strength and
  screen-shake feel.
* **Light & mood** — `Main/WorldEnvironment`: moonlight colour/energy,
  ambient, glow/bloom, fog density, contrast/saturation.
* **Shelf & walls** — `Arena/Ground`, `Arena/Walls/*Mesh` and
  `Arena/Caps` (moonlit wall rims).
* **Characters** — each `.tscn` has a `Sprite3D` with `billboard = 1`
  (always faces the camera) and a `pixel_size` that sets its height in
  metres. Swap the PNG in the Inspector to reskin instantly.
* **Difficulty** — select `Main` in `main.tscn`: `souls_required`,
  `rock_count`, `heart_count`, `enemy_spawn_interval`, `max_enemies`,
  `enemy_speed_start/_per_second/_max`.

Want a different art style? Replace the PNGs in `assets/placeholders/sprites/` — the
scenes reference them by path, so nothing else changes. Or edit
`tools/generate_sprites.py` and re-run it to regenerate all of them.

### Hand-drawn character animation

Drop a batch of frames (one PNG per frame, transparent background, shared
baseline) and run:

```sh
python3 tools/import_character_frames.py \
    --source ~/Downloads --anim attack --pattern "attack (*).png" --fps 16 --loop false
```

It writes `assets/placeholders/sprites/character/attack_strip.png` plus `attack.json`, then
set `attack_anim_path` on the `Player` node to
`res://assets/placeholders/sprites/character/attack.json`. **F** plays the attack in-game for
auditioning. Full details in `assets/README.md`.

The full character set is imported and wired — `idle`, `walk`, `run`, `slide`,
`roll`, `jump`, `attack`, `hit`, `death` (see `assets/README.md` for the table).

Playback is an **`AnimationPlayer`** (`scripts/character_player.gd`): at load,
each strip's JSON becomes an `Animation` whose single track keys `Sprite:frame`,
registered in a library on the player's `AnimationPlayer` node. The engine owns
timing, looping and seeking, and the clips show up in Godot's Animation panel,
so retiming a dash is now an editor action rather than a code edit.

Two things this replaced, both of which had shipped as bugs:

* A hand-rolled `frame += 1` ticker, with the clip length duplicated in a
  separate object.
* `hframes` **and** `region_enabled` set together. `Sprite3D` divides the region
  by `hframes`, so the two compose: each frame was drawn from a region already
  divided by the frame count — a sliver ~12–33% of a cell wide.

Gait is now `AnimationPlayer.speed_scale` (smoothed against ground speed) rather
than rewriting each clip's fps every frame.

---

## Regenerating assets

```sh
pip install --break-system-packages Pillow numpy
python3 tools/generate_sprites.py   # all PNGs
python3 tools/generate_audio.py     # sound-effect WAVs
python3 tools/generate_music.py     # music beds
```

Godot imports the PNGs on first open. Set **Filter** on the Sprite3D
(`texture_filter = 3` = linear mipmaps) for smooth downscaling, as done
here.

---

## Validation without the editor

The authoring environment had no Godot binary, so twenty checks ship with
the project:

**CI runs the game.** `.github/workflows/gates.yml` runs everything below, then
downloads Godot and actually executes the project: every script is parsed with
`--check-only`, the engine is loaded and must log no warnings, and
`tools/smoke_animation.gd` drives the AnimationPlayer for real. This exists
because nothing in this repository had ever been executed - every defect found
in one recent week was found by a human playing the game, and each would have
failed that job in under a minute. The machine that writes the code cannot
download Godot; GitHub's runners can.

**A run is played, end to end.** `tools/smoke_run.gd` starts the game, pauses
mid-run, walks the player through all four arenas, kills each wave, watches the
gate light, stands in it for the Lord, kills him, and requires the state to
become WIN. For a long time nothing verified that a run could be *finished*:
the build loaded the project, parsed every script and drove one animation, all
of it green, and the ending was a thing a person had to check by hand.

It found two real defects in its first hour. The gate announces things through
`body_entered`, which is an edge, but a player kills the Lord from inside the
gate - so the gate opened underneath him, the edge had fired minutes earlier,
and the game stayed in PLAYING with no way to finish except stepping out and
back in. And before that, the same harness had to be taught not to pass while
measuring nothing: `_finish()` was only called from `_initialize()`, so a
completed run stopped the tree silently with exit code zero. Green is not the
same as tested.

`tools/check_run_harness.py` keeps it honest - every link still asserted, every
stage it enters listed in its `STAGES` table, every property it reads by name
actually declared (a `get()` on a missing name returns null and does not error),
the dispatch targeting itself, and CI still calling it.

**Screenshots are NOT in CI, deliberately.** `tools/shoot.gd` renders the real
game to PNGs and works on real hardware in seconds:

```sh
godot --path . --script tools/shoot.gd -- --out res://preview/shots
```

It was wired into CI for one round and could not finish: a software Vulkan
rasteriser needs more than five minutes for six frames with glow, fog and
particles, so the step timed out on every run. The publish step then skipped,
the screenshots branch kept its old contents, and **a stale image read as a
fresh render for a whole round** - visual decisions were made against it. A
check that cannot complete is not a check. Run it locally instead.

**A software preview exists, and it is not the game.** `tools/preview_render.py`
projects the real scene files through the same camera class the gates use and
shades them with the real ambient, sun and fill values:

```sh
python3 tools/preview_render.py          # six stops along the corridor
python3 tools/preview_render.py --at 40  # one, at x = 40 m
```

It renders in under a second per frame, so a change can be looked at before it
is committed rather than after. It invented no art and reads nothing it does
not parse: level blocks, their tints and glow, the backdrop quads, the trim
heights on each slab, and the real character frame.

It is honest about what it cannot show - no shadows, no glow, no particles, no
billboard lean - and it is not a substitute for `tools/shoot.gd` on hardware
that can run Godot. `tools/check_backdrop.py` is the part of it that gates:
that every backdrop quad draws its art at one pixel density in both directions,
and that the layers cover every frame row below the level.

`tools/preview_ui.py` draws the three end-of-run panels on top of that render,
using the dimensions and the copy that `hud.gd` actually sets:

```sh
python3 tools/preview_ui.py     # start, victory and death screens
```

Both previews are approximations of an engine that cannot run here, and they
say so. What they are good for is the decision that used to be made blind: a
477 px wall of instructions, orphan words centred on their own line, a panel
title 68 px wider than its own border. All three were visible in one render.
`tools/check_panel_text.py` gates the last of them. `tools/preview_play.py`
draws the first frame of real gameplay - the corridor, the HUD at its real
coordinates, souls on their authored spots and a hound closing.

```sh
python3 tools/preview_play.py --at 9.6
```

These three are ways of LOOKING, and the distinction matters. A frame gate was
written against these renders and then deleted: the preview draws unshaded quads
and samples the backdrop one pixel row at a time, so the image is banded by the
renderer rather than by the game. Every emptiness test built on it either fired
on all of the frame or on none of it, and a gate that cannot fail is worse than
no gate - it converts "nobody has checked" into "the machine says it is fine".

The frame has to be judged by eye, here or on hardware. What IS gated is the
geometry: the backdrop covers the frame, its art is isotropic, panel text fits
its column, and the player is never drawn behind the floor.

**Generated assets must be reproducible.** The plates, the cliff strip, the
audio and the sprite atlases are written by `tools/*.py` and then committed, so
running a generator again must produce the same bytes or the asset and its
generator can drift apart with nobody able to say which one the game draws.
`tools/check_generators.py` fails a generator seeded from `hash()` of a string
(which Python randomises per process), from a clock, or from an address. That is
not hypothetical: the cliff strip was seeded that way and produced different art
on every run.

```sh
gdlint scripts/*.gd                 # GDScript parse + style
python3 tools/validate_project.py   # structure: paths, load_steps, nodes
python3 tools/check_api.py          # engine API: methods, properties, types,
                                    # int-vs-enum casts, and signals that are
                                    # emitted but connected to nothing
python3 tools/check_scope.py        # shadowed names: a local or parameter
                                    # reusing a member of a base class (this is
                                    # the SHADOWED_VARIABLE_BASE_CLASS warning)
python3 tools/check_level.py        # every gap is inside the jump arc
python3 tools/check_lighting.py     # decor stays out of the pickups' halos
python3 tools/check_visibility.py   # no floor drawn in front of the player
python3 tools/check_foreground_frame.py # upper/lower fillers stay at screen edges
python3 tools/check_strips.py       # strip art vs frame counts and cells
python3 tools/check_bindings.py     # no key triggers two verbs; one keyboard owner
python3 tools/check_interact.py     # shrines arm on proximity, buy on E only
python3 tools/check_ending.py       # the gate is a fight, not a door
python3 tools/check_landmarks.py    # every zone has a visible silhouette
python3 tools/check_boss.py         # boss reach, spawn, bar, stun
python3 tools/check_audio.py        # no silent cues, no orphan WAVs
python3 tools/check_enemies.py      # spawn distance, ledges, chasing
python3 tools/check_billboards.py   # flip_h polarity vs the art
python3 tools/check_draw_order.py   # render_priority: player on top
python3 tools/check_facing.py       # he turns round when he walks the other way
python3 tools/check_audio.py        # no sound is missing, unused or unconnected
python3 tools/check_smite.py        # the strike lands on the drawn frame, and
                                    # the blade reaches as far as the hitbox
python3 tools/check_level_scene.py  # the level scene is still completable
python3 tools/check_jump.py         # the jump actually leaves the ground
python3 tools/check_waves.py        # the wave curve rises, peaks last, fits the arc
python3 tools/check_shove.py        # a hound's bite staggers him, it does not
                                    # launch him across a room
python3 tools/check_arena_floor.py   # an arena is one flat, unbroken room
python3 tools/check_corridor_shape.py # the corridor has a run in it, and no runway
python3 tools/check_rewards.py      # every climb has something at the top
python3 tools/check_dash.py         # the dash covers ground a run cannot, and
                                    # no rooted verb plays a move's animation
python3 tools/check_mouse.py        # one mouse button, one verb; the wheel
                                    # reaches the sword
python3 tools/check_loops.py        # the gaits wrap; every one-shot sheet is
                                    # played once and holds its last drawing
python3 tools/check_pause.py        # Esc stops the world, R does not eat a run
python3 tools/check_run_harness.py  # the run harness still tests the whole run
python3 tools/preview_level.py      # writes preview/level_screens.png

# with an engine available, prove the animation wiring at runtime:
godot --headless --path . --script tools/smoke_animation.gd

# and play a whole run: start, pause, four waves, the gate, the Lord, the win.
# Runs in about fifteen seconds and needs nothing on screen.
godot --headless --path . --script tools/smoke_run.gd
```

**Retiming never rewrites key times.** `Animation::track_set_key_time` removes a
key and re-inserts it at the new time, and `Animation::_insert` *replaces* any
key it is `is_equal_approx` to — so the track shrinks under the loop and the game
crashes with `Index p_key_idx = 6 is out of bounds (values.size() = 6)`, even
when the loop is sized from `track_get_key_count()`. A one-shot clip is
stretched to a gameplay window with `AnimationPlayer.speed_scale` instead, which
cannot lose a key. `check_strips.py` fails if `track_set_key_time` reappears.

A pose held on a window (brace pins a 0.29 s roll to a 0.6 s guard) also owns the
reaction lock for the whole window: clearing it when the *drawing* ends lets the
gait switch clips mid-guard and lose the pose. `check_jump.py` checks both halves.

`check_api.py` also flags an **unused private variable** and a **declared but
never emitted signal**. The second is not tidiness: `signal dashed` was declared
and connected to the dash sound, but never emitted, so dashing was silent.

`check_api.py` also rejects a **bare integer where an engine call expects an
enum**, and validates `ClassName.CONSTANT` against the class reference. Both
exist because a hand-copied constant passed every check and then failed inside
the engine: `TYPE_VALUE` was set to `2`, which is actually `TYPE_ROTATION_3D`,
so every clip keyed a rotation track and Godot rejected it at runtime with
`Condition "t->type != TYPE_VALUE" is true`. Named engine constants cannot drift.

`check_api.py` also resolves **member access on a typed variable** against the
class reference, walking the inheritance chain. That is the check that catches
the class of error which broke the editor once: a variable was changed from an
object to a `String`, code still asked it for `.frame_count`, and the engine
rejected the whole script with `Cannot find member "frame_count" in base
"String"`. Method calls alone were not enough, because `.member` without
parentheses is not a call.

`validate_project.py` checks every `res://` path exists, `load_steps`
counts, `$Node` paths match their scenes, `class_name` uniqueness, that no
transform has a mirrored basis, and that the camera actually frames the
whole shelf inside the 16:9 window without hiding the floor under the HUD.

The transforms deserve one warning: `.tscn` stores `Transform3D` as basis
**rows** followed by the origin, so a node's local axes are the *columns* of
those nine numbers. Reading them as axes transposes the basis, and a transposed
rotation matrix is the inverse — a camera pitched 44° down becomes one pitched
44° up. That is precisely what happened here: the preview tool transposed them,
drew a convincing diorama while the engine rendered nothing but sky, and the
validator's framing maths agreed with the preview. Both readers are fixed, and
both now refuse a camera whose forward vector does not point down
(`validate_project.py` reports `Camera3D looks UP at the sky`).

`check_api.py` is the one that catches editor errors like
`Function "get_global_mouse_position()" not found in base self`: it parses
every call in every script and every property in every scene, then verifies
them against the Godot class reference (methods, members, signals and
constants, following the inheritance chain). It also checks that
`@onready var x: SomeType = $Node` matches the node's real type.

The class reference comes from the committed index
`tools/godot_api_4_7.json` (86 classes, built from
`godotengine/godot@4.7.2-stable`), so it runs offline on any checkout. When
you move to a new Godot release, regenerate it:

```sh
git clone --filter=blob:none --sparse --depth 1 \
    --branch 4.7.2-stable https://github.com/godotengine/godot /tmp/godot
cd /tmp/godot && git sparse-checkout set doc/classes && cd -
python3 tools/sync_api_index.py --docs /tmp/godot/doc/classes --version 4.7
```

`preview_level.py` reads the floor blocks out of `level.tscn` and the camera
out of `camera_rig.gd`, then renders all four screens with the same
projection the game uses. The framing in `preview/level_screens.png` is what
the game shows (subject to Godot's lighting and shadow nuances).

`check_level.py` is the other half of that: it integrates the real jump arc
and fails if any gap in the scene is wider than a running jump. A level
whose gaps are 2.2 m against a 2.53 m reach has no margin for input jitter,
and that is exactly the kind of mistake that ships.

### Two rules the preview cannot check

`preview_level.py` paints back-to-front by hand, so it will happily draw a floor
in front of the character or light a boulder with a soul's halo and look
plausible. Both of those shipped as visible defects, so each has its own gate.

**`check_visibility.py`** — the camera sits 17 m back and tilts 8 degrees down,
so it sees the *top* of the floor. Any slab depth in front of the character
projects below his feet and paints over his shins; 25 px of him disappeared that
way. Collision and appearance are now separate: `SLAB_DEPTH` (1.2 m) is an
invisible walkable plane centred on the play plane, while the visible slab
(`SLAB_SIZE_Z`, 0.85 m) sits entirely *behind* it. Its front face ends at
`PLAY_Z`, so it recedes away from the camera and his own feet hide its edge.
The gate reads the offset the floor blocks actually carry in the scene and fails if the visible
slab ever reaches in front of the play plane again.

**`check_jump.py`** — the static gates cannot see a logic bug, and one shipped:
the jump set `velocity.y = jump_velocity` and then the "stand on the floor"
branch overwrote it with the -0.1 floor bias, because `is_on_floor()` is a cached
result from the *previous* `move_and_slide`. The jump animation played and he
never left the ground. This gate reads the floor-bias guard straight out of
`player.gd` and runs the real constants through that branching order, so it
fails if the guard loses its `and not jumped_now`.

It also integrates the arc a **tapped** press and a **held** press produce, and
fails if they are the same height — which is what shipped for many rounds: every
press produced the identical 1.33 m, so the jump was a fixed parabola the player
rode rather than a move he made. The cut is a *cap* on the remaining rise, and
the check distinguishes a missing cut from an inverted one, because an
unconditional assignment reads identically in the source and would make a tap
go *higher*.

> The first draft of that check asserted a tap must clear a hound's bite. That
> was wrong twice: 1.28 m is a **horizontal** reach, and getting over a hound is
> the **leap**'s verb (`leap_distance` 2.6 m, `vault_range`). What a short jump
> can really break is the level — `check_level.py` buys its margin from the
> walker's reach at full height — so the floor is a fraction of that reach.

**`check_lighting.py`** — souls and hearts carry a 2.8 m `OmniLight3D`. Decor
parked behind the lane turns cyan inside that range and reads as an unexplained
glowing box floating beside the player. Fixed shards are held clear of every
halo, and `main.gd` asks `level.decor_clear_of_light()` before accepting a
rubble spot — which only works because souls now spawn *before* rocks, so the
pickups exist to be avoided. The gate proves the clearance, measures the
worst-case clear floor per zone, and checks that spawn order in `main.gd`.

---

## Controls recap / troubleshooting

* **Editor reports a parse error in a script?** Run
  `python3 tools/check_api.py` — it names the file, line and bad method.
* **Opening the project with an older Godot?** `project.godot` declares
  `4.7`; 4.7.x is what this was built against, so use 4.7 or newer.
* **Nothing happens on F5?** Make sure `scenes/main.tscn` is the main
  scene (Project → Project Settings → Run → Main Scene), or run
  `scenes/main.tscn` directly with F6.
* **Sprites look blurry?** Lower `pixel_size`, or set the Sprite3D
  `texture_filter` to *Nearest* for a pixel-art look.
* **Too easy / too hard?** The `Main` exports scale the whole difficulty
  curve; `enemy_speed_start` and `enemy_spawn_interval` are the two big
  levers.
* **Window too small?** `display/window/size/viewport_*` in
  `project.godot`; the game stretches with `canvas_items` + `keep`.

---

## Next steps

The current slice has a complete paired character animation set and a run-ending
story arc. The next priorities are in-engine playtesting, polishing the first
run and ending presentation, and adding encounter variety only where playtests
show it improves the combat. See `DESIGN.md` for the story spine and roadmap.

---

## The four-screen level

The game is a side-scroller: twelve screens of 14 m, 170 m of corridor, grouped
into four three-screen **zones**, one per background palette.

```
zone 1  x   0..42   the shelf    flat ground, one jump at a time — the tutorial
zone 2  x  42..84   the ascent   stacked steps up to 2 m, linked by causeways
zone 3  x  84..126  the ruins    a broken high spine, joined by sloped stone bridges
zone 4  x 126..170  the portal   connected platforms lead safely to the dais
```

It runs **38 s in a straight sprint and 40-64 s collecting**: long enough for the
four acts to register, short enough to retry without resenting it.

**The level is the scene.** `scenes/level.tscn` holds the corridor as real
nodes — 36 `Block`s under `Floors`, a `Marker3D` per soul spot and per
checkpoint, a `MeshInstance3D` per shard. Open it in the editor and you can see
the jumps and drag a ledge; there is no build step and no table to cross-check.

`level.gd` no longer authors anything. In `_ready()` it reads the blocks back
into a cached span list, so "what is the ground height at x?" never touches the
scene per frame, and an edit in the editor takes effect without a code change.

Moving a floor used to be a one-line edit in a const array; it is now a drag in
the editor. `tools/build_level_scene.py` wrote the scene once — after that the
scene is authoritative and the tool refuses to overwrite your edits unless you
pass `--force`.

A `Block` is solid in the editor too: `scenes/block.tscn` holds a real
`CollisionShape3D` and `MeshInstance3D` as child nodes. It used to be a bare
`StaticBody3D` whose shape and mesh were created in `_ready()`, which meant
every floor was shapeless until the game ran — and Godot said so once per block:
*"This node has no shape, so it can't collide or interact with other objects."*

`block.gd` now only keeps those two nodes in step with a single `size` export,
and `level.gd` reads the collision shape rather than the export, so if the two
ever disagree the thing that actually collides wins.

Both sub-resources are declared `resource_local_to_scene = true`, and that is
load-bearing rather than tidiness. Godot hands every instance of a
`PackedScene` the **same** sub-resource object unless it is local to the scene,
so a block's `size` setter was writing to the one `BoxShape3D` all 36 floors
held — the level collapsed into 36 copies of whichever block loaded last, the
player fell through the world and the first step killed him. `check_level_scene.py`
now fails if any per-instance geometry in `block.tscn` is shared.

Because the layout is now editable by hand, `tools/check_level_scene.py` proves
it still describes a completable corridor: every floor has a width, the corridor
reaches the portal, no gap exceeds the jump reach, every pickup marker hangs
over real floor, and every checkpoint is on solid ground.

**The level is checked, not just authored.** `tools/check_level.py` integrates
the real jump arc — same gravity, jump velocity and speeds as `player.gd` —
and fails the build if a gap is wider than a running jump or a step is higher
than the jump clears. The first draft shipped a 10.3 m gap against a 2.53 m
reach; that is the kind of thing a screenshot hides and this catches.

**Falling** is no longer lethal. Every gap between authored platforms gets a
walkable stone causeway, sloped to meet platforms at different heights. If a
physics edge case still sends the player below the route, they are returned to
the path without losing health. Permadeath is for the hounds, not the terrain.

### Controls

| Input | Action |
|---|---|
| **A / D** (or arrows) | Move along the corridor |
| **Space** | Jump — coyote time 0.1 s, input buffered 0.12 s |
| **Shift / left click** | Dash — 0.18 s, slips through hounds |
| **E / right click** | Leap — a longer jump that vaults and staggers a hound |
| **Q** | Brace — soak one bite, then a longer invulnerable window |
| **X** | Draw or sheathe the sword — sheathed is 1.10× faster but kills nothing |
| **F** | Smite — knock a hound back |
| **Esc** | Pause / resume |
| **R** | Restart the run |
| **Enter** | Start from the menu |

Every key owns exactly one verb. The action map is built at startup from the
same `VERB_KEYS` table the player falls back to when the map is missing, so the
two can never disagree. Space does not start the run or press a menu button:
the menu button is click-only (`focus_mode = FOCUS_NONE`) and Enter is handled
explicitly.

The billboard turns to face the way he is walking: every strip is drawn facing
right, so walking left is the mirrored draw. `_set_facing()` is the only writer
of `sprite.flip_h` — the verbs (leap, dash, smite, flinch) go through the same
call, so a pose can never leave him looking the wrong way.

Movement reads one axis only. This is a side-scroller, so Y belongs to gravity;
reading a two-axis direction and normalising it made him run at 71% speed
whenever he jumped while running.

Aiming is gone on purpose: in profile there is no ground plane to raycast onto,
so dash, leap and smite point where you are heading.

### Music

Two looping beds, both generated by `tools/generate_music.py`:

| Bed | When |
|---|---|
| `chase.wav` | the run — 90 BPM, A minor pentatonic ostinato over a kick |
| `menu.wav` | the start panel, death and win screens — 60 BPM, no kick |

They are pentatonic on purpose: no seconds or tritones to clash with the sound
effects, and no leading tone, so the loop point can never land on an unresolved
note. The seam is also masked — the chase bed ends on a kick, which is where a
drum loop is supposed to restart.

Looping is set in code (`AudioStreamWAV.loop_mode` in `audio_manager.gd`), not in
an `.import` file. The WAVs are generated, so an import setting would be one more
thing to keep in sync, and a fresh clone would otherwise play each bed once and
fall silent.

Sound effects are stereo-free single-channel WAVs played through a pool of six
`AudioStreamPlayer`s, so a busy moment cannot cut its own sound off.

### Backgrounds

`assets/placeholders/textures/backgrounds/` contains three generated layers,
built by `tools/make_backgrounds.py` and used by `scenes/main.tscn`:

- `far_plate.png` — the continuous, four-zone distant panorama.
- `mid_plate.png` — transparent rock silhouettes for the midground.
- `cliff_strip.png` — the cliff face directly below the playable shelf.

They are flat textures on parallax quads; replacing them with final art keeps
the same scene structure and framing constraints.

### Souls are a route, not a scatter

Souls live on `Marker3D` nodes under `SoulSpots` in `level.tscn`, and every spot is deliberately
somewhere that costs something: the high ledge above the ruins, the far side
of a pit, a wisp hanging over a gap that only exists if you commit to the jump.

A run picks **one spot per zone first**, then fills from the rest, so you
always cross all four screens but never run the identical route twice. Souls
used to be the goal (five of them opened the gate). They are now a **currency**:
one per hound killed, plus whatever the route gives, spent at the shrines.
`check_level.py` proves each spot is reachable — a soul you cannot reach makes
the level unfinishable, which is worse than an unjumpable gap because it only
shows up at the end of a run. It also rejects a spot whose height is out of
range over its own ledge: heights are **relative to the surface**, and writing
an absolute number by mistake floats the soul out of reach (the first draft
of this route had souls 2.65 m over the ruins).

### Hounds cannot jump

This is the load-bearing rule of the side view. A hound stops at the lip of any
gap wider than 0.7 m and paces instead of walking in. Handing the hounds the
player's jump makes every gap worthless, because the thing chasing you crosses
it as easily as you do.

Simulated over 300 runs of the authored level, holding everything else fixed:

| Hound speed | Player uses the verbs | Player never does |
|---|---|---|
| 2.8 m/s | never touched | never touched |
| 3.6 m/s | 64 / 300 die | 71 / 300 die |
| 4.4 m/s | **17 / 300 die** | 71 / 300 die |

Using dash and leap roughly halves the deaths. (That table predates the wave
redesign — it measured the old endless chase. The verbs did not change, so it
still says the right thing about them; the difficulty numbers above no longer
describe the level.)

### Length: why twelve screens and not four

The first version was four screens — 56 m, which is **12 seconds** of running at
4.4 m/s. That is not a level, it is a corridor with a portal at the end, and no
amount of tuning fixes it: hound speed, souls and gaps all have to fit inside
twelve seconds, so the whole chase is over before it starts.

Twelve screens is 170 m. The jump arc caps how *dense* it can be — a running
jump reaches 2.53 m, so gaps can never exceed about 2.1 m — which means length
can only come from more corridor, not from wider spacing. The result is
38 s of sprint and up to 64 s with detours.

`check_level.py` now enforces a floor on this as well: under nine screens and it
fails, because the four zones cannot breathe in less.

The endless hound curve that used to live here is gone. Hounds no longer trickle
in from off-screen at an accelerating rate — they arrive as **four fixed waves**
in four rooms, and the wave ends when the player has killed it.

### How long the slice actually is

The corridor is 170 m and the player runs 4.4 m/s, so crossing it is ~39 s.
On top of that, four waves of 2/3/4/6 hounds at roughly 2 s of work each plus
the walk between rooms:

| Player | Fight | Walking | Total |
|---|---|---|---|
| never hit, kills quickly | ~28 s | ~106 s | **2.2 min** |
| ordinary first run | ~51 s | ~106 s | **2.6 min** |
| struggling, retreating a lot | ~78 s | ~106 s | **3.1 min** |

Walking dominates, which is the honest read of a first vertical slice: the
fights are the *spice*, not yet the bulk. Pushing the total to a comfortable
3–4 minutes means more corridor or more hounds per room, and both are content
decisions for after the sword art lands, when the per-kill timing stops being
an estimate.

### The arc: four rooms, a golden-ratio spine

A vertical slice needs a shape, not just a list of fights. The shape here is
drawn from the golden ratio, at three levels at once:

| | |
|---|---|
| **Length** | the four rooms are 16 s → 22 s → 31 s → 43 s of work: a geometric ramp, each 1.386× the one before |
| **Climax position** | the last room starts at **61.8%** of the level's length, so the peak of the pressure curve and the position of the goal are the same moment |
| **Release** | the last kill LIGHTS the gate and the gate calls out the Lord: the four rooms were teaching one sentence — read the tell, punish the recovery — and he is where the player says it back. An earlier build opened the gate on the last hound and the fight's lesson was never examined |

Between the rooms the spawning stops: the corridor is the valley between beats,
and the only thing that happens in it is the shrine. Without those rests the
four wave lengths would be one unbroken climb, and a curve with no valley has
nothing to climb out of.

**The step is 1.386, not φ, and that distinction is the honest part.** Four
equal-ratio stages put the last one at `(1 + r + r²) / (1 + r + r² + r³)` of
the total, and that equals 0.618 only when **r = 1.3858** — not when r = φ. The
first draft of this table claimed "each wave ~φ apart" *and* "climax at 61.8%"
with lengths of 20/25/32/40. It was neither: the steps were 1.25 and the
climax sat at 65.8%. The constraint is now solved once, in `WAVE_STEP`, and the
numbers follow it.

`tools/check_waves.py` (#13 in the gate list) holds the design to that claim in
code rather than in this paragraph. It parses `WAVES` and `WAVE_STEP` out of
`wave_director.gd` and fails if:

- a wave gets shorter, or the step between waves is not constant;
- the realised climax is more than 1.5 points off 61.8%;
- the climax does not match the step the code *claims* (which catches the
  original bug exactly: right-sounding prose, wrong numbers);
- the last wave is not the biggest, or swift hounds appear in wave 1 or fill a
  whole wave;
- `level.tscn` has a different number of arena markers than there are waves.

A design assertion that nothing checks is a sentence in a comment.
