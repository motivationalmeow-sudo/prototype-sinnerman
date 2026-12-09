# Replacing placeholder assets

Replace assets in this folder with files using the same names to keep the game
references intact. If you change a name, update the matching `preload()`,
`load()` or scene resource path. The project is tuned to the supplied art's
framing, so check the player in motion after changing a sprite.

## Sprite artwork

- `sprites/player.png`: transparent billboard, feet at the bottom edge; used
  when animation sheets are unavailable.
- `sprites/hound.png`: transparent side-view hound, drawn facing left.
- `sprites/rock_1.png` through `rock_3.png`, `soul.png`, `heart.png`,
  `portal_closed.png`, `portal_open.png`, and `ankh.png`: transparent PNGs;
  pickup/portal sprites are centred for their scene pivots.
- `sprites/character/` and `sprites/character_unarmed/`: frame strips plus
  JSON metadata. Preserve each strip's frame count, cell dimensions, and the
  metadata keys; use `tools/import_character_frames.py` to build a compatible
  replacement set from individual frames.

## Texture artwork

Keep tiling textures seamless where noted in `../README.md`; keep alpha on
`smoke.png`, `soft_dot.png`, and `vignette.png`. Region plates live in
`textures/backgrounds/` and should retain their existing dimensions so the
background meshes continue to frame correctly.

## Audio

Replace `.wav` files in `audio/` with `.wav` or `.ogg` versions using the same
basename. The audio manager skips missing files, but the `tools/check_audio.py`
check expects the complete set.

For a full list of uses and visual constraints, see [`../README.md`](../README.md).

## In-game art review

Launch the standalone gallery scene after replacing assets to inspect the main
sprites, animation strips, and environment textures together:

```sh
godot --path . scenes/art_gallery.tscn
```

It cycles the included idle/run strips and returns to the game with **Esc**.
Check that silhouettes remain readable at the displayed scale, frames align
without jitter, and textures retain transparency and seamless tiling.
