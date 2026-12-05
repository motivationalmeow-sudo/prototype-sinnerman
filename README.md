# SINNERMAN: RUN

A tiny **roguelike chase-escape prototype** inspired by the song
*"Sinnerman"* — *“Oh, Sinnerman, where you gonna run to?”*

You are the Sinnerman. The hounds are coming. You cannot fight —
you can only **run**. Collect souls, open the portal, escape.
Die, and a new floor is dealt. That is the roguelike.

Built with **Godot 4.3** for **PC** (Windows / Linux / macOS).
All assets are Godot-editable: scenes, scripts, and colours live
in the editor — no baked-in binary assets required.

---

## Quick start (Godot editor)

1. Install **Godot 4.3** (or newer 4.x) from <https://godotengine.org/download>
2. Open Godot → **Import…** → select this folder's `project.godot`
3. Press **F5** (Run Project) or the ▶ button. The main scene is
   `scenes/main.tscn`.

No export templates or addons needed to play in the editor.

### Export a PC build

1. In Godot: **Project → Export… → Add… → Windows Desktop** (or Linux/macOS)
2. Set the export path (e.g. `build/sinnerman.exe`)
3. Install the matching export templates when prompted, then **Export Project**

A starter `export_presets.cfg` is included — edit it in the
Export dialog if needed.

---

## How to play

| Input | Action |
|---|---|
| **WASD / Arrow keys** | Move |
| **Mouse** | Aim (you face the cursor) |
| **Left Click / Space / Shift** | **Dash** toward the mouse — brief i-frames, slips past hounds |
| **R** | Restart run (new floor) |
| **Enter** | Start / restart from menu |

**Goal:** collect **5 souls** → the portal opens → touch the portal to escape.

**Rules of the run:**
- Hounds (black, red eyes) chase you. Touch = lose 1 ♥ (3 ♥ total).
- You have **no attack**. Rocks block hounds — run behind them.
- Dash has a cooldown (see the DASH bar, top right).
- New hounds spawn in waves, and they get faster the longer you run.
- A heart pickup heals 1 ♥.
- Death = permadeath. A fresh floor (new rocks, souls, spawns) is dealt every run.
- Your best souls / fastest escape are saved (`user://sinnerman_save.cfg`).

---

## Project layout

```
project.godot            Godot 4.3 project (1152×648, GL Compatibility)
icon.svg                 Project icon (edit in any SVG editor / Godot)
scenes/
  main.tscn              Root scene: background, walls, containers, HUD
  player.tscn            The Sinnerman (CharacterBody2D + Polygon2D cloak)
  enemy.tscn             A Hound (chase AI, red eyes)
  pickup.tscn            Soul / Heart (Area2D, `kind` in Inspector)
  rock.tscn              Rock obstacle (random shape per spawn)
  exit_portal.tscn       Portal to the Lord (closed → open)
scripts/
  main.gd                Game manager: states, procedural floor, waves, save
  player.gd              Movement, dash, HP, knockback, i-frames
  enemy.gd               Chase AI, separation, wobble, catch check
  pickup.gd              Bob / spin / collect
  rock.gd                Random rock shape, size, colour
  exit_portal.gd         Closed/open states, spin / pulse
  hud.gd                 All UI built in code (labels, panels, buttons)
  background.gd          Sea/rock floor drawn in code (colours editable)
  audio_manager.gd       Loads assets/audio/*.wav by name
assets/
  audio/*.wav            Generated SFX (see tools/generate_audio.py)
tools/
  generate_audio.py      Regenerate the WAV sound effects (stdlib only)
DESIGN.md                Game design doc: theme, loop, roadmap
```

### Editing assets in Godot

Everything visual is a **Polygon2D** node in a scene, or a colour
export in a script — select any node in the editor and tweak it:

- **Player cloak / face / eyes:** `scenes/player.tscn` → `Visual`, `Face`, `EyeL/R`
- **Hound look:** `scenes/enemy.tscn` → `Visual`, `EarL/R`, `EyeL/R`
- **Soul / heart colours:** `scenes/pickup.tscn` (or `scripts/pickup.gd`)
- **Rock size:** `scenes/rock.tscn` → `min_radius` / `max_radius` in Inspector
- **Floor / sea colours:** `scripts/background.gd` exports
- **Difficulty:** `scenes/main.tscn` → `Main` node exports
  (`souls_required`, `rock_count`, `enemy_spawn_interval`, speeds…)
- **Sounds:** replace files in `assets/audio/` (WAV/OGG), or re-run
  `python3 tools/generate_audio.py`

To add real sprite textures later: import a PNG into `assets/`,
then add a `Sprite2D` child to `player.tscn` / `enemy.tscn` and
assign the texture in the Inspector. The Polygon2D visuals can
stay as a fallback / shadow.

---

## Design notes

See [DESIGN.md](DESIGN.md) for the full design doc: song verses →
mechanics mapping, the roguelike loop, and a roadmap (more floors,
hound types, a proper soundtrack, sprite art, export presets…).

## Status

Tiny prototype: **1 floor, fully playable loop** (menu → run →
win/dead → new run). Next steps are listed in DESIGN.md.
