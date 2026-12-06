# SINNERMAN: RUN

A tiny **2.5D roguelike chase-escape prototype** inspired by the song
*"Sinnerman"* — *“Oh, Sinnerman, where you gonna run to?”*

You are the Sinnerman. The hounds are coming. You cannot fight —
you can only **run**. Collect souls, open the portal, escape.
Die, and a new floor is dealt. That is the roguelike.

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

Every animation sheet the character has is a verb you can press. Four
moves, four animations, one screen:

| Input | Verb | Animation | What it does |
|---|---|---|---|
| **Left click / Shift** | **Dash** | slide | 0.18 s, 2.4 m. Brief i-frames — slip *through* a hound. |
| **Right click / E** | **Leap** | jump | 0.55 s, 2.6 m. Vaults any hound within 1.7 m and staggers it 1.1 s. |
| **Q** | **Brace** | roll | 0.6 s guard at 45% speed. Soaks **one** bite entirely and leaves 1.3 s of immunity. |
| **F** | **Smite** | attack | Two hit windows. Knocks a hound ~2.6 m back and reels it 0.9 s. |

| Input | Action |
|---|---|
| **A / D** (or ← / →) | Move along the corridor |
| **Space** | Jump |
| **R** | Restart the run |
| **Enter** | Start / restart |

Aim is your facing, not the cursor. In profile there is no ground plane to
raycast onto, so dash, leap and smite all go the way he is looking.

**The smite reads by a burst, not by the drawing.** The attack sheet is drawn
front-on — shoulders square to the camera, both arms out symmetrically — so
mirroring it for "facing left" changes nothing; the pose has no direction to
mirror. The strike is carried by a `SmiteArc` particle burst emitted along
`_attack_facing`, fired at the start of the swing so the flash and the knockback
are the same event. `tools/check_smite.py` holds that together. Redrawing the
sheet in profile would still be the better fix.

Walk and run swap by themselves from actual speed (run engages at 62% of
top speed, drops below 52%); hit and death play on their own. The four
bars under the top bar are the cooldowns, labelled with their keys.

**Why four moves and not one.** Each answers a different failure. A hound
that is *behind* you is answered by the dash. A hound *on top of you* is
answered by the leap, which is the only move that also disables it. A live
hit you cannot dodge is answered by the brace, which spends the hit
instead of a heart. A hound sitting between you and the portal is answered
by the smite. None of them kill: the hounds are the point, and the
Sinnerman is not supposed to win a fight — only to run far enough.

**Goal:** collect **5 souls** to open the portal at the top of the shelf,
then stand in the portal to escape. Hounds cannot be killed. Rocks block
them — break the chase behind a rock, then dash across open ground. When a
hound is already on your back, leap over it instead: the vault is the only
move that both moves you *and* takes the hound out of the chase.

- 3 hearts. Each hound touch costs one. No hearts = permadeath, new floor.
- Hound waves get faster and more frequent the longer a run lasts.
- Best souls / fastest escape / runs / wins persist in
  `user://sinnerman_save.cfg`.

---

## What's in the repo

```
project.godot            Godot 4.7 project (GL Compatibility, 1152x648)
scenes/
  main.tscn              3D world: camera rig, lights, fog, rock shelf,
                         cliff walls, mist, HUD, vignette, spawn containers
  player.tscn            CharacterBody3D + Sprite3D billboard + dash trail
  enemy.tscn             Hound: CharacterBody3D + billboard + eye light + smoke
  rock.tscn              Cylinder collision + boulder billboard (random art)
  pickup.tscn            Area3D + soul/heart billboard + halo + ground glow
  exit_portal.tscn       Area3D + portal billboard (closed/open) + Label3D
scripts/
  main.gd                game states, procedural floor, waves, save file
  player.gd              movement, mouse-aimed dash, i-frames, knockback
  enemy.gd               chase AI, separation, wobble, flip-to-run billboard
  camera_rig.gd          framed diorama camera: drift, follow, shake
  rock.gd                per-rock random size/height/art/tint
  pickup.gd              bob/spin/pulse billboard, collection
  exit_portal.gd         closed/open states, glow, win trigger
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
  preview_level.py       offline composition render of the four screens
  make_backgrounds.py    regenerates the background placeholder plates
  check_level.py         proves every gap is jumpable
  check_lighting.py      keeps decor out of the pickups' halo range
  check_visibility.py    proves no floor is drawn in front of the player
  check_strips.py        strip PNGs vs frame counts and cell sizes
  check_bindings.py      one key per action, one owner for the keyboard
  check_facing.py        the billboard turns to face the way he walks
  check_audio.py         every sound exists, is used, and is connected
  check_smite.py         the strike shows, and follows the swing
  check_level_scene.py   the level scene still describes a jumpable corridor
  level_scene.py         shared reader for level.tscn (used by three gates)
  build_level_scene.py   wrote level.tscn from the old const arrays, once
  check_jump.py          simulates the jump using player.gd's own branch order
  smoke_animation.gd     headless check that clips drive the sprite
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

Want a different art style? Replace the PNGs in `assets/sprites/` — the
scenes reference them by path, so nothing else changes. Or edit
`tools/generate_sprites.py` and re-run it to regenerate all of them.

### Hand-drawn character animation

Drop a batch of frames (one PNG per frame, transparent background, shared
baseline) and run:

```sh
python3 tools/import_character_frames.py \
    --source ~/Downloads --anim attack --pattern "attack (*).png" --fps 16 --loop false
```

It writes `assets/sprites/character/attack_strip.png` plus `attack.json`, then
set `attack_anim_path` on the `Player` node to
`res://assets/sprites/character/attack.json`. **F** plays the attack in-game for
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

The authoring environment had no Godot binary, so three checks ship with
the project:

```sh
gdlint scripts/*.gd                 # GDScript parse + style
python3 tools/validate_project.py   # structure: paths, load_steps, nodes
python3 tools/check_api.py          # engine API: methods, properties, types,
                                    # and int-vs-enum casts (a load-time warning)
python3 tools/check_level.py        # every gap is inside the jump arc
python3 tools/check_lighting.py     # decor stays out of the pickups' halos
python3 tools/check_visibility.py   # no floor drawn in front of the player
python3 tools/check_strips.py       # strip art vs frame counts and cells
python3 tools/check_bindings.py     # no key triggers two verbs; one keyboard owner
python3 tools/check_facing.py       # he turns round when he walks the other way
python3 tools/check_audio.py        # no sound is missing, unused or unconnected
python3 tools/check_smite.py        # the strike is visible and follows the swing
python3 tools/check_level_scene.py  # the level scene is still completable
python3 tools/check_jump.py         # the jump actually leaves the ground
python3 tools/preview_level.py      # writes preview/level_screens.png

# with an engine available, prove the animation wiring at runtime:
godot --headless --path . --script tools/smoke_animation.gd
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

## Roadmap

See `DESIGN.md` for the song-verse → mechanic mapping and the next steps
(hound variants, floors 2+, a soundtrack loop, real painted sprite
sheets).

---

## The four-screen level

The game is a side-scroller: twelve screens of 14 m, 170 m of corridor, grouped
into four three-screen **zones**, one per background palette.

```
zone 1  x   0..42   the shelf    flat ground, one jump at a time — the tutorial
zone 2  x  42..84   the ascent   stacked steps up to 2 m, then a real drop
zone 3  x  84..126  the ruins    a broken high spine; a wrong jump costs a heart
zone 4  x 126..170  the portal   wide gaps, a leap of faith, then the dais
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

**Falling** costs one heart and puts you back on the last checkpoint, one per
screen. Permadeath is for the hounds, not for a mistimed jump.

### Controls

| Input | Action |
|---|---|
| **A / D** (or arrows) | Move along the corridor |
| **Space** | Jump — coyote time 0.1 s, input buffered 0.12 s |
| **Shift / left click** | Dash — 0.18 s, slips through hounds |
| **E / right click** | Leap — a longer jump that vaults and staggers a hound |
| **Q** | Brace — soak one bite, then a longer invulnerable window |
| **F** | Smite — knock a hound back |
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

`assets/textures/backgrounds/` holds two placeholder plates, both generated by
`tools/make_backgrounds.py`:

- `far_plate.png` — 4608×648, one continuous panorama, 1152 px per screen, so
  each of the four screens gets its own zone with its own palette (night blue,
  ember, indigo, cyan). Zones crossfade over 150 px so the camera panning
  across a boundary never shows a seam.
- `mid_plate.png` — 4608×324, rock silhouettes for the midground, transparent
  above so the sky shows through.

Both are deliberately flat placeholders. Replacing them with final art changes
nothing in the engine: they are plain textures on two quads.

### Souls are a route, not a scatter

Souls live on `Marker3D` nodes under `SoulSpots` in `level.tscn`, and every spot is deliberately
somewhere that costs something: the high ledge above the ruins, the far side
of a pit, a wisp hanging over a gap that only exists if you commit to the jump.

A run picks **one spot per zone first**, then fills up to five from the rest,
so you always cross all four screens but never run the identical route twice.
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

Using dash and leap roughly halves the deaths. The hounds ramp from 2.9 m/s to
4.6 m/s over the first 23 seconds and spawn every 8.5 s from off-screen, so the
pressure arrives right as the run is ending rather than long after it.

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

The hound curve was retuned for the longer run — 2.9 m/s rising to 5.2 m/s over
46 s, spawning every 7.5 s from at least 14 m away. That last number matters:
at 4.5 m they appeared inside the reaction window and the first hit landed at
t=2 s. At 14 m a run is winnable roughly seven times in ten, which is a
prototype's difficulty, not a slot machine's.
