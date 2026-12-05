# Assets

## Audio (`audio/`)

Generated WAV sound effects. Regenerate with:

```sh
python3 tools/generate_audio.py
```

Or drop in your own `.wav` / `.ogg` files with the same names —
`scripts/audio_manager.gd` loads them by name and silently skips
any that are missing.

## Sprites (future)

There are no sprite textures yet — all visuals are Polygon2D
nodes in the scenes (editable in Godot) plus code-drawn
background. To add sprites:

1. Put PNGs in `assets/` (e.g. `assets/player.png`)
2. In Godot, select `scenes/player.tscn` → add a `Sprite2D` child
3. Assign the texture in the Inspector, adjust offset/scale

Godot will generate `.import` files on first import — commit those.
