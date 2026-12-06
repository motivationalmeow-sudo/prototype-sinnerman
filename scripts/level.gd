class_name Level
extends Node3D
## The four-screen side-scrolling level.
##
## Everything is authored as data in SCREENS and built into real geometry, so a
## designer can move a ledge by editing one Vector3 instead of opening the
## scene. The layout is deterministic: same blocks every run, because a
## side-scroller is remembered by its jumps, not by its randomness. Hounds and
## souls are the only things that move or vary.
##
## Coordinates: X runs along the corridor (left to right), Y is up, Z is depth.
## The play plane is Z = 0 and the camera looks from +Z, so the player sees the
## corridor in profile. Level geometry is centred on Z = 0 and a couple of
## metres deep so blocks have visible sides.

const PLAY_Z: float = 0.0
## A screen is 14 m wide, matching the 26 deg FOV at 17 m back in the side rig.
const SCREEN_WIDTH: float = 14.0
const SCREEN_COUNT: int = 4

## The run starts at x = 0 and the portal sits at the far end of screen 4.
const START_X: float = 0.0
const PORTAL_X: float = 54.0

## Solid floors, authored as [x_start, x_end, top_y]. A gap between two spans
## is a jump; there is no floor inside a gap, so falling in it is a fall. Every
## span is checked against the real jump arc by tools/check_level.py.
##
## Ground level is y = 0 and every span is a surface you can stand on, so the
## numbers read as a profile of the corridor from left to right.
const SOLIDS: Array = [
	# --- screen 1 (0..14): the shelf. flat, one jump, nothing to fall from.
	[0.0, 10.9, 0.0],
	[12.6, 17.0, 0.0],
	# --- screen 2 (14..28): the first ascent, stepped, then a drop.
	[18.0, 19.2, 0.9],
	[20.4, 24.6, 1.7],
	[25.8, 30.0, 0.0],
	# --- screen 3 (28..42): the ruins. broken, high, and narrow.
	[31.2, 32.4, 1.1],
	[33.6, 35.2, 2.1],
	[36.4, 38.0, 2.1],
	[38.0, 40.5, 0.0],
	# --- screen 4 (42..56): the last climb and the portal landing.
	[42.1, 46.0, 0.0],
	[46.8, 48.2, 1.0],
	[49.2, 50.6, 1.8],
	[51.8, 57.0, 0.0],
]

## Depth of every floor: how thick the visible slab is and how deep the
## collider runs. Kept generous so a fall beside a ledge still looks solid.
const SLAB_DEPTH: float = 1.2
const SLAB_SIZE_Z: float = 2.4

## Decoration only: pillars and floating shards, no collision, so the profile
## does not read as a floating strip of grey rectangles.
const SHARDS: Array = [
	[5.2, 1.15, 1.1], [15.3, 0.75, 1.4], [27.9, 0.85, 1.2],
	[34.4, 2.75, 0.9], [44.1, 0.7, 1.3], [53.0, 0.6, 1.6],
]

## Kill planes: falling past these Y values counts as a fall.
const FALL_Y: float = -4.2

## Ledges worth a respawn marker: (x, y) — where to put the player back if he
## falls nearby, so a mistimed jump costs a heart, not the whole run.
## Where souls may appear, as [x, height_above_ground]. Authored rather than
## random: every spot is deliberately somewhere that costs something to reach —
## the high ledges, the far side of a gap, the top of the ruins — so collecting
## all five means using the level instead of running along its floor.
##
## A run picks one per screen plus a random fill, so the route is learnable but
## never identical twice. tools/check_level.py proves every spot is reachable.
const SOUL_SPOTS: Array = [
	# screen 1: on the floor, then a wisp hanging over the first gap
	[5.2, 0.55], [11.75, 1.15],
	# screen 2: floor, the top step, and the floor after the drop
	[16.0, 0.55], [22.5, 0.55], [27.0, 0.55],
	# screen 3: the two high ruins, and the ledge before them
	[31.8, 0.55], [34.4, 0.55], [37.2, 0.55], [39.2, 0.55],
	# screen 4: the climb, then the landing by the portal
	[44.0, 0.55], [47.5, 0.55], [49.9, 0.55], [53.0, 0.55],
]

## Hearts are rare and off the main line. A heart over a gap only exists if you
## commit to the jump, which is the right price for a heal.
const HEART_SPOTS: Array = [
	[9.4, 0.55], [41.3, 1.05], [37.2, 0.55],
]

## Respawn markers, one per screen, all on solid ground. Only the X matters:
## the surface height is looked up, so moving a span cannot leave a checkpoint
## hovering in mid-air.
const CHECKPOINTS: Array = [
	Vector2(1.2, 0.0),
	Vector2(16.0, 0.0),
	Vector2(27.5, 0.0),
	Vector2(39.0, 0.0),
	Vector2(52.5, 0.0),
]

const BlockScene = preload("res://scenes/block.tscn")


func _ready() -> void:
	_build_geometry()


func _build_geometry() -> void:
	var geometry := Node3D.new()
	geometry.name = "Geometry"
	add_child(geometry)

	for span in SOLIDS:
		var x0: float = float(span[0])
		var x1: float = float(span[1])
		var top: float = float(span[2])
		_add_solid(geometry, (x0 + x1) * 0.5, top - SLAB_DEPTH * 0.5,
			x1 - x0, SLAB_DEPTH)

	# Side rails: invisible, so the camera never sees an edge and the player
	# cannot walk off the ends of the corridor.
	_add_solid(geometry, -2.2, 1.5, 0.6, 8.0)
	_add_solid(geometry, 58.2, 1.5, 0.6, 8.0)

	# Decoration: no collision, purely to break up the silhouette.
	var decor := Node3D.new()
	decor.name = "Decor"
	add_child(decor)
	for shard in SHARDS:
		var shard_mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.28, float(shard[2]), 0.8)
		shard_mesh.mesh = box
		shard_mesh.position = Vector3(float(shard[0]), float(shard[1]), -1.2)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.16, 0.18, 0.24)
		mat.roughness = 0.9
		shard_mesh.material_override = mat
		decor.add_child(shard_mesh)


func _add_solid(parent: Node3D, centre_x: float, centre_y: float,
		size_x: float, size_y: float) -> void:
	var block := BlockScene.instantiate()
	block.set("size", Vector3(size_x, size_y, SLAB_SIZE_Z))
	block.position = Vector3(centre_x, centre_y, PLAY_Z)
	# Higher and nearer the portal reads cooler and darker.
	var t: float = clampf(centre_x / (SCREEN_WIDTH * SCREEN_COUNT), 0.0, 1.0)
	block.set("tint", Color(0.34, 0.37, 0.46).lerp(Color(0.17, 0.21, 0.30), t))
	parent.add_child(block)


func level_length() -> float:
	return SCREEN_WIDTH * SCREEN_COUNT


func screen_at(x: float) -> int:
	return clampi(int(floor(x / SCREEN_WIDTH)), 0, SCREEN_COUNT - 1)


func ground_height_at(x: float) -> float:
	## Top surface of the highest solid span under this X, or 0.0 if there is
	## no floor there (a gap) — callers should check is_solid_at() first.
	var best: float = -1.0
	for span in SOLIDS:
		var x0: float = float(span[0])
		var x1: float = float(span[1])
		if x >= x0 and x <= x1:
			best = maxf(best, float(span[2]))
	return maxf(best, 0.0)


func is_solid_at(x: float) -> bool:
	## Is there floor at this X? Gaps are not just visual: nothing is placed
	## over them and falling in one is a fall.
	for span in SOLIDS:
		if x >= float(span[0]) and x <= float(span[1]):
			return true
	return false


func is_below_fall_line(y: float) -> bool:
	return y < FALL_Y


func respawn_point_for(x: float) -> Vector3:
	## The nearest checkpoint behind (or at) the player, so a fall never skips
	## forward. Falling on the last screen returns to that screen's start.
	var best_x: float = float((CHECKPOINTS[0] as Vector2).x)
	for point in CHECKPOINTS:
		var v: Vector2 = point as Vector2
		if v.x <= x + 0.6:
			best_x = v.x
	return Vector3(best_x, ground_height_at(best_x) + 0.15, PLAY_Z)
