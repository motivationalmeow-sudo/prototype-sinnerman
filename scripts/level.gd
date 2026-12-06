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

## Where actors stand: the FRONT edge of the floor slab.
##
## This is the whole depth rule of the side view. The camera looks slightly
## down, so any floor in front of an actor draws over his feet — with him mid
## slab, 25 px of his shins disappeared into the ledge. Standing him on the
## front edge means every bit of floor is *behind* him and recedes away, so
## nothing occludes him and the surface he stands on is still visible.
const PLAY_Z: float = 0.45
## A screen is 14 m wide, matching the 26 deg FOV at 17 m back in the side rig.
## Twelve screens, grouped into four three-screen zones, one per background
## palette: the first draft was four screens total, which is only 53 m and 12
## seconds of running once the jump arc caps the spacing.
const SCREEN_WIDTH: float = 14.0
const SCREEN_COUNT: int = 12
## Screens per palette zone.
const SCREENS_PER_ZONE: int = 3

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
	# === ZONE 1 - the shelf (x 0..42). Wide ground, one jump at a time: this
	# is where the player learns the arc, so nothing here is tight.
	[0.0, 10.9, 0.0],
	[12.6, 19.5, 0.0],
	[21.2, 24.4, 0.9],           # first step up
	[25.6, 31.0, 0.0],
	[32.6, 36.0, 0.0],           # a wider gap than the first
	[37.4, 42.0, 0.0],
	# === ZONE 2 - the ascent (x 42..84). Height enters: stacked steps, then a
	# drop that has to be taken rather than climbed down.
	[43.2, 46.0, 0.8],
	[47.0, 50.2, 1.6],
	[51.2, 55.0, 1.6],
	[55.9, 60.0, 0.0],           # the drop lands here
	[61.4, 62.6, 1.0],
	[63.6, 68.0, 2.0],
	[69.2, 72.4, 0.0],
	[73.6, 78.0, 0.0],
	# === ZONE 3 - the ruins (x 84..126). Broken and narrow: the first place a
	# wrong jump loses a heart instead of a step.
	[79.4, 84.0, 1.0],           # carries the climb out of the ascent
	[84.8, 86.0, 2.0],
	[86.8, 88.0, 2.6],           # highest point on the route
	[88.9, 90.1, 2.0],
	[91.0, 95.0, 1.0],
	[96.2, 97.4, 1.8],
	[98.4, 99.6, 2.6],
	[100.6, 103.0, 1.4],
	[104.2, 108.0, 0.4],
	[109.4, 114.0, 0.0],
	# === ZONE 4 - the portal (x 126..168). Long gaps, a leap of faith, then the
	# dais. The last stretch is deliberately sparse so the run can be read.
	[115.4, 120.0, 0.0],
	[121.8, 126.0, 0.8],         # 1.8 m gap, rising: the tightest jump
	[127.0, 130.0, 1.6],
	[131.0, 136.0, 1.6],
	[137.4, 140.4, 0.4],
	[141.4, 147.0, 0.0],
	[148.8, 152.0, 1.0],
	[153.0, 156.4, 1.8],
	[157.4, 163.0, 0.6],
	[164.2, 170.0, 0.0],         # the portal landing
]

## Depth of every floor slab. This is COLLISION only: a thin plane the player
## walks on, reaching far enough forward that his capsule is never half off the
## edge of it.
const SLAB_DEPTH: float = 1.2
## Depth of the part you can SEE. The visible slab sits entirely BEHIND the play
## plane (.z <= PLAY_Z), so it can never draw over the character, and the
## character's feet hide its front edge instead. Making it deep enough to stand
## on is what clipped his legs: the camera's 8 deg downward tilt drew the floor
## in front of him across his shins.
const SLAB_SIZE_Z: float = 0.85

## Decoration only: pillars and floating shards, no collision, so the profile
## does not read as a floating strip of grey rectangles.
##
## Shards sit at z = -1.2, which is within the 2.8 m reach of a soul's halo. A
## dark slab lit from 1.7 m away turns cyan and reads as an unexplained glowing
## box floating beside the player, so each shard is kept outside every pickup's
## halo radius: decor must stay out of the light.
const SHARDS: Array = [
	[7.9, 1.15, 1.1], [17.3, 0.75, 1.4], [27.9, 0.85, 1.2],
	[34.4, 2.75, 0.9], [41.8, 0.7, 1.3], [49.4, 0.6, 1.6],  # see tools/check_lighting.py
]

## Reach of a pickup's halo and how far above it the light sits. Mirrored from
## scenes/pickup.tscn; tools/check_lighting.py fails if the two drift apart.
const HALO_RANGE: float = 2.8
const HALO_LIFT: float = 0.8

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
	# zone 1 - the shelf: floor, then a wisp over the second gap
	[5.2, 0.55], [31.8, 0.55], [36.7, 1.15],
	[13.5, 0.55], [14.5, 0.55],
	# zone 2 - the ascent: each step top, then the drop's far side
	[44.6, 0.55], [48.6, 0.55], [53.0, 0.55], [66.0, 0.55],
	[70.5, 0.55], [76.0, 0.55],
	# zone 3 - the ruins: the high spine, and the narrow ledges either side
	[85.2, 0.55], [87.4, 0.55], [92.5, 0.55], [98.9, 0.55],
	[101.8, 0.55], [106.0, 0.55],
	# zone 4 - the portal: the climb, the widest gap, the landing
	[117.5, 0.55], [128.5, 0.55], [133.5, 0.55], [143.5, 0.55],
	[150.2, 0.55], [155.0, 0.55], [160.5, 0.55], [167.0, 0.55],
]

## Hearts are rare and off the main line. A heart over a gap only exists if you
## commit to the jump, which is the right price for a heal.
const HEART_SPOTS: Array = [
	[20.35, 1.05],    # over the first step gap: you have to commit to it
	[90.55, 1.05],    # over the ruins gap
	[147.9, 1.05],   # over the long gap before the last climb
]

## Respawn markers, spread through the zones, all on solid ground. Only the X matters:
## the surface height is looked up, so moving a span cannot leave a checkpoint
## hovering in mid-air.
const CHECKPOINTS: Array = [
	Vector2(1.2, 0.0),      # zone 1 start
	Vector2(26.0, 0.0),     # zone 1, after the first step
	Vector2(56.5, 0.0),     # zone 2, after the big drop
	Vector2(74.0, 0.0),     # zone 2, before the ruins climb
	Vector2(110.0, 0.0),    # zone 3, after the spine
	Vector2(142.0, 0.0),    # zone 4, before the last gaps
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
	block.set("size", Vector3(size_x, size_y, SLAB_DEPTH))
	# Collision is centred on the play plane so the player's capsule always has
	# floor under it. The visible slab is thinner and pushed entirely behind
	# that plane: its front face ends at PLAY_Z, so it recedes away from the
	# camera instead of rearing up in front of the character's legs.
	block.set("visual_size", Vector3(size_x, size_y, SLAB_SIZE_Z))
	block.set("visual_offset_z", PLAY_Z - SLAB_SIZE_Z * 0.5)
	block.position = Vector3(centre_x, centre_y, PLAY_Z)
	# Higher and nearer the portal reads cooler and darker.
	var t: float = clampf(centre_x / (SCREEN_WIDTH * SCREEN_COUNT), 0.0, 1.0)
	block.set("tint", Color(0.34, 0.37, 0.46).lerp(Color(0.17, 0.21, 0.30), t))
	parent.add_child(block)


func level_length() -> float:
	return SCREEN_WIDTH * SCREEN_COUNT


func screen_at(x: float) -> int:
	return clampi(int(floor(x / SCREEN_WIDTH)), 0, SCREEN_COUNT - 1)


func zone_at(x: float) -> int:
	## Which palette zone an X falls in. Four zones of three screens each; the
	## background plates are cut per zone, which is why this exists separately
	## from screen_at().
	return clampi(int(floor(x / (SCREEN_WIDTH * SCREENS_PER_ZONE))), 0, 3)


func zone_start(zone: int) -> float:
	return float(zone) * SCREEN_WIDTH * SCREENS_PER_ZONE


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


func decor_clear_of_light(x: float, y: float, z: float = -0.6) -> bool:
	## Is a piece of set dressing far enough from every soul and heart that their
	## halo cannot light it?
	##
	## Dark props parked behind the lane are lit by a soul's OmniLight3D from
	## about 1.7 m away and turn bright cyan. Flattened against the night they
	## read as an unexplained glowing box floating beside the player, not as
	## rock, so decor has to stay out of the light rather than be re-coloured.
	var here := Vector3(x, y, z)
	for spot in SOUL_SPOTS + HEART_SPOTS:
		var spot_x: float = float(spot[0])
		var spot_y: float = ground_height_at(spot_x) + float(spot[1]) + HALO_LIFT
		if here.distance_to(Vector3(spot_x, spot_y, PLAY_Z)) <= HALO_RANGE:
			return false
	return true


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
