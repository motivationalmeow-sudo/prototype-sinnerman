class_name Level
extends Node3D
## The four-screen side-scrolling level.
##
## The layout lives in scenes/level.tscn as real nodes: one Block per floor,
## Marker3D per soul spot, MeshInstance3D per shard. Open the scene and you can
## see the jumps and drag a ledge.
##
## This script no longer builds anything. It reads the nodes back into the cache
## the rest of the game asks about - "what is the ground height at x?", "is there
## floor here?" - so gameplay never parses the scene per frame, and edits made in
## the editor take effect without touching code.
##
## The layout is deterministic: same ledges every run, because a side-scroller is
## remembered by its jumps, not by its randomness. Hounds and souls are the only
## things that move or vary.
##
## Coordinates: X runs along the corridor (left to right), Y is up, Z is depth.
## The play plane is Z = 0 and the camera looks from +Z, so the player sees the
## corridor in profile. Level geometry is centred on Z = 0 and a couple of
## metres deep so blocks have visible sides.

## Where actors stand: in front of the floor slab's front FACE, not its centre.
##
## The depth rule of the side view, and it has now been got wrong twice in the
## same direction. The camera looks 8 deg down, so a floor slab draws over the
## bottom of anything standing behind its front face. The first attempt stood
## him at the slab's centre and lost 25 px of his shins; the second stood him at
## `0.45`, which IS the centre in world Z (floors are authored at
## position.z = 0.45) - the number was read off the block's position and
## mistaken for its front face, which is 0.45 + 0.025 + 0.85/2 = 0.90. The
## boots went behind the slab's front WALL and were cut off in a hard horizontal
## cut, with only skin-coloured floor visible below the knee.
##
## A billboarded sprite makes it worse: with `billboard = 1` the quad stands
## perpendicular to the CAMERA, not to the floor, so at 8 deg his boots hang
## `half * sin(8)` = 0.156 m further toward the camera than his node. Every term
## below is derived from the geometry it describes, so none can drift.
const SLAB_SIZE_Z: float = 0.85
const VISUAL_OFFSET_Z: float = 0.025
const FLOOR_Z: float = 0.45
## How far in front of the slab's front FACE the actor's node stands.
##
## `ground * sin(pitch)` = 0.140 m, and it is derived shape rather than taste.
## A billboard leans back with the camera, so the character's boots sit that far
## BEHIND his node (his head sits the same amount in front, which is why he
## leans back slightly - correct for a camera looking down). Standing the NODE on
## the face therefore buries the boots 14 cm behind the wall.
##
## With the node 0.140 m out, the boots land exactly on the face: level with the
## slab's near edge on screen, in front of the wall, with nothing drawn over
## them. Both neighbours fail visibly - further out and the boots drop below the
## near edge and paint onto the wall (he reads as sunk in a hole); further in and
## the wall cuts them off in a hard horizontal line.
##
## The sign matters and I had it backwards once: the boots swing AWAY from the
## camera, so this clearance is positive. check_visibility.py measures the boots
## against the wall, the near edge and the far edge, and fails on any of them.
const ACTOR_CLEARANCE_Z: float = 0.1403
const PLAY_Z: float = FLOOR_Z + VISUAL_OFFSET_Z + SLAB_SIZE_Z * 0.5 \
		+ ACTOR_CLEARANCE_Z
## A screen is 14 m wide. This is a DESIGN grid - where zones begin and end and
## which screen a marker belongs to - not a measurement of the frame. It was 14
## because that was the frame at 26 deg; the lens is 29.6 deg now and shows
## 15.02 m, and the two are deliberately left apart rather than re-cut: moving
## the grid would move every zone boundary under the landmarks built on them
## for no gain, since a screen boundary is never drawn anywhere the player can
## see it. What matters is that 14 is not SMALLER than the frame, or a "screen"
## would be a window onto one.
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

## Depth of every floor slab. Read back from the scene's block `size`, but kept
## here as the authoring convention: a floor's collision box is SLAB_DEPTH tall
## and the visible slab is thinner and recessed.
const SLAB_DEPTH: float = 1.2

## Reach of a pickup's halo and how far above it the light sits. Mirrored from
## scenes/pickup.tscn; tools/check_lighting.py fails if the two drift apart.
const HALO_RANGE: float = 2.8
const HALO_LIFT: float = 0.8
const INTERACTIVE_PROP_SCRIPT := preload("res://scripts/interactive_prop.gd")

## Kill planes: falling past these Y values counts as a fall.
const FALL_Y: float = -1.25

## Soul and heart spot positions, read from their Marker3D nodes. Public
## because main.gd places pickups at them.
var soul_spots: Array[Vector3] = []
var heart_spots: Array[Vector3] = []
## Built from the scene in _ready(): one entry per Floor node.
## Each is {x0, x1, top} - the span the floor covers and the surface height.
var _spans: Array[Dictionary] = []



func _ready() -> void:
	_read_solids()
	_read_spots()
	_build_bridges()
	_build_props()
	_build_gap_water()


func _build_props() -> void:
	## Scatter sparse, interactive dressing on broad platforms, away from their
	## edges. Alternate grass, flowers and loose rubble for a lived-in path.
	var index := 0
	for span in _spans:
		var x0 := float(span["x0"])
		var x1 := float(span["x1"])
		if x1 - x0 < 7.0:
			continue
		var prop := INTERACTIVE_PROP_SCRIPT.new() as InteractiveProp
		prop.kind = index % 3
		var region := zone_at((x0 + x1) * 0.5)
		match prop.kind:
			InteractiveProp.Kind.GRASS:
				prop.tint = [Color(0.27, 0.55, 0.33), Color(0.42, 0.64, 0.67), Color(0.63, 0.52, 0.27), Color(0.27, 0.57, 0.53)][region]
			InteractiveProp.Kind.FLOWER:
				prop.tint = [Color(0.78, 0.39, 0.58), Color(0.67, 0.78, 0.87), Color(0.94, 0.56, 0.24), Color(0.65, 0.43, 0.82)][region]
			InteractiveProp.Kind.RUBBLE:
				prop.tint = [Color(0.43, 0.48, 0.53), Color(0.48, 0.59, 0.68), Color(0.6, 0.43, 0.29), Color(0.35, 0.51, 0.5)][region]
		# Repeatable per-platform variation: a little asymmetry without random
		# placements changing between runs or crowding the jump lane.
		var variation := fposmod((x0 + 7.0) * 0.173, 1.0)
		prop.scale = Vector3.ONE * (0.82 + variation * 0.32)
		prop.rotation.y = variation * TAU
		prop.position = Vector3(lerpf(x0 + 1.0, x1 - 1.0, 0.35 + variation * 0.3), float(span["top"]), 0.68)
		add_child(prop)
		index += 1


func _build_bridges() -> void:
	## A few narrow gaps get rough stone causeways. They are real walkable
	## platforms, not decoration; the remaining gaps stay lethal-water jumps.
	if _spans.size() < 2:
		return
	var sorted := _spans.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["x0"]) < float(b["x0"]))
	var bridge_count := 0
	for i in range(sorted.size() - 1):
		if bridge_count >= 3:
			break
		var left: Dictionary = sorted[i]
		var right: Dictionary = sorted[i + 1]
		var x0 := float(left["x1"])
		var x1 := float(right["x0"])
		var gap := x1 - x0
		# Leave the level's tiny seams alone; bridges should read as a feature.
		if gap < 0.65 or gap > 1.15:
			continue
		var top := (float(left["top"]) + float(right["top"])) * 0.5
		var span := gap + 0.12
		var bridge := StaticBody3D.new()
		bridge.name = "StoneBridge_%02d" % bridge_count
		bridge.collision_layer = 2
		bridge.collision_mask = 0
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(span, 0.18, 0.78)
		collision.shape = shape
		collision.position = Vector3(0.0, -0.09, 0.45)
		bridge.add_child(collision)
		var deck := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = shape.size
		deck.mesh = mesh
		var bridge_region := zone_at((x0 + x1) * 0.5)
		var stone := StandardMaterial3D.new()
		stone.albedo_color = [Color(0.25, 0.32, 0.32), Color(0.28, 0.39, 0.46), Color(0.43, 0.34, 0.24), Color(0.24, 0.37, 0.34)][bridge_region]
		stone.roughness = 0.9
		deck.material_override = stone
		deck.position = collision.position
		bridge.add_child(deck)
		# Two slim worn coping stones frame the walkable deck and catch the
		# moonlight, making the narrow crossing legible against the water.
		var coping_material := StandardMaterial3D.new()
		coping_material.albedo_color = stone.albedo_color.lightened(0.22)
		coping_material.roughness = 0.76
		for side in [-1.0, 1.0]:
			var coping := MeshInstance3D.new()
			var coping_mesh := BoxMesh.new()
			coping_mesh.size = Vector3(span, 0.07, 0.08)
			coping.mesh = coping_mesh
			coping.material_override = coping_material
			coping.position = Vector3(0.0, 0.04, 0.45 + side * 0.36)
			bridge.add_child(coping)
		bridge.position = Vector3((x0 + x1) * 0.5, top, 0.0)
		add_child(bridge)
		_spans.append({"x0": x0, "x1": x1, "top": top})
		bridge_count += 1


func _build_gap_water() -> void:
	## Shallow, dark water sits beneath every authored platform gap. It is
	## scenery rather than a collider: touching it is handled by the fall plane.
	if _spans.size() < 2:
		return
	var sorted := _spans.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["x0"]) < float(b["x0"]))
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/gap_water.gdshader") as Shader
	for i in range(sorted.size() - 1):
		var left: Dictionary = sorted[i]
		var right: Dictionary = sorted[i + 1]
		var x0 := float(left["x1"])
		var x1 := float(right["x0"])
		if x1 - x0 < 0.12:
			continue
		var water := MeshInstance3D.new()
		water.name = "LethalWater_%02d" % i
		var plane := PlaneMesh.new()
		plane.size = Vector2(x1 - x0, 3.6)
		water.mesh = plane
		water.material_override = material
		water.position = Vector3((x0 + x1) * 0.5, FALL_Y - 0.02, 0.0)
		add_child(water)


func _read_solids() -> void:
	## A floor is a Block with a size and a world position, so its span and its
	## surface are derived, not authored twice. Move or resize the block in the
	## editor and every query below follows: nothing else needs restating.
	_spans.clear()
	var floors := get_node_or_null("Floors")
	if floors == null:
		push_warning("Level: no Floors node; the corridor will have no ground")
		return
	for child in floors.get_children():
		var body := child as StaticBody3D
		if body == null:
			continue
		# A rail is a wall, not a surface.
		if not bool(body.get("visible_block")):
			continue
		# Read the COLLISION shape, not the `size` export: the shape is what the
		# player actually stands on, so if the two ever disagree, the shape is
		# the truth and everything that reasons about the floor should agree
		# with the thing that collides.
		var box := _collision_box(body)
		if box == null or box.size.x <= 0.0:
			continue
		var origin := body.global_position
		_spans.append({
			"x0": origin.x - box.size.x * 0.5,
			"x1": origin.x + box.size.x * 0.5,
			"top": origin.y + box.size.y * 0.5,
		})


func _collision_box(body: StaticBody3D) -> BoxShape3D:
	## The block's collider as a box, or null if it has none.
	for child in body.get_children():
		var shape_node := child as CollisionShape3D
		if shape_node != null:
			return shape_node.shape as BoxShape3D
	return null


func _read_spots() -> void:
	## Pickups are placed at these markers, so moving a soul in the editor moves
	## where it can appear - there is no second list of coordinates.
	soul_spots.clear()
	for marker in _markers_under("SoulSpots"):
		soul_spots.append(marker.global_position)
	heart_spots.clear()
	for marker in _markers_under("HeartSpots"):
		heart_spots.append(marker.global_position)


func _markers_under(node_name: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var parent := get_node_or_null(node_name)
	if parent == null:
		return out
	for child in parent.get_children():
		var marker := child as Node3D
		if marker != null:
			out.append(marker)
	return out


func shrines_node() -> Node3D:
	## The shrines are authored in this scene, but main.gd has to subscribe to
	## their signals. Reaching into an instanced scene by node path only works
	## once that scene is in the tree, which is NOT true on the frame main.tscn's
	## _ready() runs - so the lookup lives here, called through the typed
	## reference, and resolves correctly whenever it is asked.
	return get_node_or_null("Shrines") as Node3D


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
	## Top surface of the highest floor under this X, or 0.0 if there is no floor
	## there (a gap) — callers should check is_solid_at() first.
	var best: float = -1.0
	for span in _spans:
		if x >= float(span["x0"]) and x <= float(span["x1"]):
			best = maxf(best, float(span["top"]))
	return maxf(best, 0.0)


func is_solid_at(x: float) -> bool:
	## Is there floor at this X? Gaps are not just visual: nothing is placed
	## over them and falling in one is a fall.
	for span in _spans:
		if x >= float(span["x0"]) and x <= float(span["x1"]):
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
	for spot in soul_spots + heart_spots:
		## The marker sits at the pickup's own height, and the light sits
		## HALO_LIFT above it.
		var light := spot + Vector3(0.0, HALO_LIFT, 0.0)
		if here.distance_to(light) <= HALO_RANGE:
			return false
	return true


func is_below_fall_line(y: float) -> bool:
	return y < FALL_Y


func respawn_point_for(x: float) -> Vector3:
	## The nearest checkpoint behind (or at) the player, so a fall never skips
	## forward. Falling on the last screen returns to that screen's start.
	## CHECKPOINTS are hand-placed Marker3D nodes; only their X matters, because
	## the surface height is looked up, so moving a floor cannot leave a
	## checkpoint hovering in mid-air.
	var best_x: float = 0.0
	var first: bool = true
	for marker in _markers_under("Checkpoints"):
		var mx: float = marker.global_position.x
		if first or mx <= x + 0.6:
			if first or mx > best_x:
				best_x = mx
				first = false
	return Vector3(best_x, ground_height_at(best_x) + 0.15, PLAY_Z)
