class_name Level
extends Node3D
## The deterministic twelve-screen side-scrolling level runtime.
##
## Each campaign scene authors a complete platform route in route_layout_json.
## This script materializes it as real Block nodes, aligns floor-attached markers
## and actors, then builds connected causeways and regional environmental dressing.
## Every stage's route is bespoke but stays fixed between runs.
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
const PLAY_Z: float = FLOOR_Z + VISUAL_OFFSET_Z + SLAB_SIZE_Z * 0.5 + ACTOR_CLEARANCE_Z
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

## The route begins at x=0 and resolves at the last raised platform.
## main.gd reads this to place the exit, keeping the authored level and goal in sync.
const START_X: float = 0.0
const PORTAL_X: float = 167.0

## Depth of every floor slab. Read back from the scene's block `size`, but kept
## here as the authoring convention: a floor's collision box is SLAB_DEPTH tall
## and the visible slab is thinner and recessed.
const SLAB_DEPTH: float = 1.2

## Reach of a pickup's halo and how far above it the light sits. Mirrored from
## scenes/pickup.tscn; tools/check_lighting.py fails if the two drift apart.
const HALO_RANGE: float = 2.8
const HALO_LIFT: float = 0.8
const BlockScene: PackedScene = preload("res://scenes/block.tscn")
const INTERACTIVE_PROP_SCRIPT := preload("res://scripts/interactive_prop.gd")
const AMBIENT_MOTE_SCRIPT := preload("res://scripts/ambient_mote.gd")
const GUIDE_LIGHT_SCRIPT := preload("res://scripts/guide_light.gd")
const STORY_REMNANT_SCRIPT := preload("res://scripts/story_remnant.gd")
const BANNER_SWAY_SCRIPT := preload("res://scripts/banner_sway.gd")
const FOG_BANK_SCRIPT := preload("res://scripts/fog_bank.gd")
const SWING_HAZARD_SCRIPT := preload("res://scripts/swing_hazard.gd")
const REGIONAL_HAZARD_SCRIPT := preload("res://scripts/regional_hazard.gd")
const REGION_STONE_TEXTURES: Array[Texture2D] = [
	preload("res://assets/placeholders/textures/stone_hero.png"),
	preload("res://assets/placeholders/textures/stone_frost.png"),
	preload("res://assets/placeholders/textures/stone_ash.png"),
	preload("res://assets/placeholders/textures/stone_drowned.png"),
]

## Kill planes: falling past these Y values counts as a fall.
const FALL_Y: float = -1.25

## Editor-authored pendulum positions as (world X, height above floor).
## Stage variants override this array to change hazard rhythm without copying
## the full corridor scene or changing its tested jump geometry.
@export var arena_hazard_positions: Array[Vector2] = [Vector2(43.0, 1.05)]
## Stable 0..24 campaign index. Nonzero profiles reshape minor stepping stones
## so each stage has its own skyline while the connected causeways preserve a
## safe, continuous route.
@export_range(0, 24, 1) var route_profile: int = 0
## Explicit JSON platform descriptors: [centre X, top Y, width]. Each stage
## scene owns a complete route instead of inheriting the generic floor plan.
@export_multiline var route_layout_json: String = ""
var route_platforms: Array[Vector3] = []

## Optional dressing layers stay exposed for per-stage art direction. The default
## keeps the route legible: authored landmarks and structural thresholds remain,
## while scattered accents can be enabled selectively in the Inspector.
@export_group("Art Direction")
@export var show_ground_scatter: bool = false
@export var show_roadside_offerings: bool = false
@export var show_ambient_motes: bool = false
@export var show_weather_and_fog: bool = false
@export var show_side_props: bool = false
@export var show_facade_accents: bool = false
@export_range(3.0, 12.0, 0.1) var facade_joint_spacing: float = 5.2
@export var show_landmark_story_details: bool = false
@export var show_start_threshold: bool = true
@export_group("Regional Palette")
@export var region_color_zone0: Color = Color(0.34, 0.42, 0.37, 1.0)
@export var region_color_zone1: Color = Color(0.38, 0.52, 0.58, 1.0)
@export var region_color_zone2: Color = Color(0.55, 0.42, 0.30, 1.0)
@export var region_color_zone3: Color = Color(0.32, 0.48, 0.45, 1.0)

## Soul and heart spot positions, read from their Marker3D nodes. Public
## because main.gd places pickups at them.
var soul_spots: Array[Vector3] = []
var heart_spots: Array[Vector3] = []
## Built from the scene in _ready(): one entry per Floor node.
## Each is {x0, x1, top} - the span the floor covers and the surface height.
var _spans: Array[Dictionary] = []


func _ready() -> void:
	_load_route_layout()
	_apply_route_profile()
	_read_solids()
	_prune_floating_debris()
	_read_spots()
	_build_bridges()
	_build_platform_masonry()
	if show_ground_scatter:
		_build_region_ground_detail()
	_build_region_thresholds()
	_build_arena_runes()
	if show_side_props:
		_build_props()
	_build_region_landmarks()
	_build_world_silhouettes()
	if show_start_threshold:
		_build_start_threshold()
	_detail_placed_landmarks()
	if show_roadside_offerings:
		_build_story_remnants()
	if show_ambient_motes:
		_build_ambient_motes()
	if show_weather_and_fog:
		_build_region_weather()
		_build_fog_banks()
	_build_portal_guide_lights()
	_build_gap_water()
	_build_jump_telegraphs()
	_build_arena_hazard()
	_build_world_mechanics()


func _detail_placed_landmarks() -> void:
	## The original landmark silhouettes were plain cuboids. Give each broad
	## ruin a capstone, inset face courses, and a faint carved light channel.
	## Decorative meshes are non-colliding; the existing gameplay geometry stays.
	var landmarks := get_node_or_null("Landmarks") as Node3D
	if landmarks == null:
		return
	var seam_material := StandardMaterial3D.new()
	seam_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	seam_material.albedo_color = Color(0.018, 0.028, 0.06)
	var trim_material := StandardMaterial3D.new()
	trim_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trim_material.albedo_color = Color(0.13, 0.23, 0.37)
	trim_material.emission_enabled = true
	trim_material.emission = Color(0.035, 0.085, 0.18)
	trim_material.emission_energy_multiplier = 0.35
	var rune_material := StandardMaterial3D.new()
	rune_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rune_material.albedo_color = Color(0.18, 0.49, 0.82)
	rune_material.emission_enabled = true
	rune_material.emission = Color(0.045, 0.2, 0.48)
	rune_material.emission_energy_multiplier = 0.5
	var zone_trims: Array[Color] = [
		Color(0.34, 0.42, 0.37),
		Color(0.38, 0.52, 0.58),
		Color(0.55, 0.42, 0.3),
		Color(0.32, 0.48, 0.45)
	]
	for child in landmarks.get_children():
		var pillar := child as MeshInstance3D
		if pillar == null:
			continue
		var source_box := pillar.mesh as BoxMesh
		if source_box == null:
			continue
		var width := source_box.size.x * pillar.scale.x
		var height := source_box.size.y * pillar.scale.y
		var depth := source_box.size.z * pillar.scale.z
		if height < 2.8 or width < 0.95:
			continue
		var center := pillar.position
		var zone := zone_at(center.x)
		var landmark_material := pillar.material_override as StandardMaterial3D
		if landmark_material != null:
			landmark_material = landmark_material.duplicate() as StandardMaterial3D
			landmark_material.albedo_texture = REGION_STONE_TEXTURES[zone]
			pillar.material_override = landmark_material
		var masonry_trim := trim_material.duplicate() as StandardMaterial3D
		masonry_trim.albedo_color = zone_trims[zone]
		masonry_trim.emission = zone_trims[zone] * 0.1
		var masonry_rune := rune_material.duplicate() as StandardMaterial3D
		masonry_rune.albedo_color = zone_trims[zone].lightened(0.12)
		masonry_rune.emission = zone_trims[zone].lightened(0.06) * 0.2
		var front_z := center.z + depth * 0.5 + 0.035
		var cap := BoxMesh.new()
		cap.size = Vector3(width + 0.16, 0.12, depth + 0.14)
		_add_landmark_detail(
			landmarks,
			cap,
			masonry_trim,
			Vector3(center.x, center.y + height * 0.5 + 0.025, center.z)
		)
		if height >= 4.0:
			for crenel_index in 2:
				var crenel := BoxMesh.new()
				var crenel_width := minf(0.26, width * 0.22)
				crenel.size = Vector3(crenel_width, 0.2 + float(crenel_index) * 0.06, depth * 0.74)
				var offset := -1.0 if crenel_index == 0 else 1.0
				_add_landmark_detail(
					landmarks,
					crenel,
					seam_material,
					Vector3(
						center.x + offset * width * 0.27,
						center.y + height * 0.5 + 0.16 + float(crenel_index) * 0.03,
						center.z
					)
				)
			# Alternate crowns lose a few chunks of stone, giving the skyline a
			# broken profile instead of repeating a clean flat cap.
			if int(round(absf(center.x))) % 2 == 0:
				for chip_index in 2:
					var chip := CylinderMesh.new()
					chip.bottom_radius = 0.16 - float(chip_index) * 0.025
					chip.top_radius = 0.035
					chip.height = 0.28 + float(chip_index) * 0.08
					chip.radial_segments = 5
					chip.rings = 1
					var chip_side := -1.0 if chip_index == 0 else 1.0
					var chip_piece := MeshInstance3D.new()
					chip_piece.mesh = chip
					chip_piece.material_override = seam_material
					chip_piece.position = Vector3(
						center.x + chip_side * width * 0.34,
						center.y + height * 0.5 + 0.11,
						center.z + chip_side * depth * 0.12
					)
					chip_piece.rotation.z = chip_side * 0.24
					chip_piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					landmarks.add_child(chip_piece)
		var plinth := BoxMesh.new()
		plinth.size = Vector3(width + 0.22, 0.18, depth + 0.18)
		_add_landmark_detail(
			landmarks,
			plinth,
			seam_material,
			Vector3(center.x, center.y - height * 0.5 + 0.09, center.z)
		)
		# A narrow recessed lancet window makes the mass read as a tower rather
		# than a blank cuboid. Its sill, side jambs, and lintel are separate stone.
		var window_y := center.y + minf(height * 0.16, 0.82)
		var window := BoxMesh.new()
		window.size = Vector3(minf(width * 0.16, 0.22), minf(height * 0.19, 0.68), 0.024)
		_add_landmark_detail(
			landmarks, window, seam_material, Vector3(center.x, window_y, front_z + 0.016)
		)
		var jamb_width := 0.035
		for side in [-1.0, 1.0]:
			var jamb := BoxMesh.new()
			jamb.size = Vector3(jamb_width, window.size.y + 0.08, 0.04)
			_add_landmark_detail(
				landmarks,
				jamb,
				masonry_trim,
				Vector3(
					center.x + side * (window.size.x * 0.5 + jamb_width * 0.5),
					window_y,
					front_z + 0.026
				)
			)
		var sill := BoxMesh.new()
		sill.size = Vector3(window.size.x + 0.13, 0.045, 0.07)
		_add_landmark_detail(
			landmarks,
			sill,
			masonry_trim,
			Vector3(center.x, window_y - window.size.y * 0.5 - 0.035, front_z + 0.03)
		)
		var lintel := BoxMesh.new()
		lintel.size = Vector3(window.size.x + 0.13, 0.045, 0.07)
		_add_landmark_detail(
			landmarks,
			lintel,
			masonry_trim,
			Vector3(center.x, window_y + window.size.y * 0.5 + 0.035, front_z + 0.03)
		)
		var window_glow := BoxMesh.new()
		window_glow.size = Vector3(0.025, window.size.y * 0.56, 0.03)
		_add_landmark_detail(
			landmarks, window_glow, masonry_rune, Vector3(center.x, window_y, front_z + 0.035)
		)
		for band_y in [center.y - height * 0.34, center.y + height * 0.32]:
			var band := BoxMesh.new()
			band.size = Vector3(width * 0.82, 0.055, 0.035)
			_add_landmark_detail(landmarks, band, seam_material, Vector3(center.x, band_y, front_z))
			var inlay := BoxMesh.new()
			inlay.size = Vector3(width * 0.78, 0.022, 0.045)
			_add_landmark_detail(
				landmarks, inlay, masonry_trim, Vector3(center.x, band_y + 0.045, front_z + 0.008)
			)
		# A paired vertical groove and one cyan rune slit add scale and purpose
		# to each tower, visible even against the very dark night palette.
		for side in [-1.0, 1.0]:
			var groove := BoxMesh.new()
			groove.size = Vector3(0.032, minf(height * 0.58, 3.2), 0.026)
			_add_landmark_detail(
				landmarks,
				groove,
				seam_material,
				Vector3(center.x + side * width * 0.28, center.y, front_z + 0.008)
			)
		var rune := BoxMesh.new()
		rune.size = Vector3(0.045, minf(height * 0.26, 0.82), 0.035)
		_add_landmark_detail(
			landmarks, rune, masonry_rune, Vector3(center.x, center.y + 0.04, front_z + 0.018)
		)
		# Projecting, offset stone bosses break up the remaining broad face into
		# believable masonry courses. Each tower gets a slightly different rhythm.
		var course_count := int(clampf(floor(height / 1.35), 2.0, 5.0))
		for course_index in course_count:
			var side := -1.0 if (course_index + int(absf(center.x) * 0.1)) % 2 == 0 else 1.0
			var boss := BoxMesh.new()
			boss.size = Vector3(
				minf(0.24, width * 0.19), 0.12 + float(course_index % 2) * 0.04, 0.075
			)
			var boss_y := center.y - height * 0.31 + float(course_index) * height * 0.145
			_add_landmark_detail(
				landmarks,
				boss,
				masonry_trim,
				Vector3(center.x + side * width * 0.34, boss_y, front_z + 0.045)
			)
		# A pair of broken diagonal scars suggests age without painting a noisy
		# texture over the silhouette or adding any collision geometry.
		for scar_index in 2:
			var scar := BoxMesh.new()
			scar.size = Vector3(0.26 + float(scar_index) * 0.12, 0.035, 0.028)
			var scar_side := -1.0 if scar_index == 0 else 1.0
			var scar_piece := MeshInstance3D.new()
			scar_piece.mesh = scar
			scar_piece.material_override = seam_material
			scar_piece.position = Vector3(
				center.x + scar_side * width * 0.32,
				center.y - height * 0.22 + float(scar_index) * 0.38,
				front_z + 0.012
			)
			scar_piece.rotation.z = scar_side * 0.28
			scar_piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			landmarks.add_child(scar_piece)


func _add_landmark_detail(
	parent: Node3D, mesh: PrimitiveMesh, material: Material, at: Vector3
) -> void:
	var detail := MeshInstance3D.new()
	detail.mesh = mesh
	detail.material_override = material
	detail.position = at
	detail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(detail)


func _region_color(zone: int, lightness: float = 0.0) -> Color:
	## All region-coded dressing shares one editable hue per zone. Detail layers
	## derive lighter or darker values rather than drifting into new palettes.
	var palette: Array[Color] = [
		region_color_zone0,
		region_color_zone1,
		region_color_zone2,
		region_color_zone3,
	]
	var base := palette[clampi(zone, 0, 3)]
	return base.lightened(lightness) if lightness >= 0.0 else base.darkened(-lightness)


func _build_start_threshold() -> void:
	## A world-specific arrival monument gives each chapter a strong silhouette
	## before the player reaches the first arena. The floating title makes the
	## transition legible even when the player skips the intro cutscene.
	var world_index := clampi(floori(float(route_profile) / 5.0), 0, 4)
	var world_names: Array[String] = [
		"THE BROKEN MARCH", "THE PALE FROST", "THE ASHEN WASTE",
		"THE VERDANT RUIN", "THE STARLESS DEEP"
	]
	var world_colors: Array[Color] = [
		Color(0.46, 0.62, 0.58), Color(0.48, 0.78, 1.0), Color(1.0, 0.39, 0.18),
		Color(0.39, 0.86, 0.48), Color(0.48, 0.42, 1.0)
	]
	var threshold := Node3D.new()
	threshold.name = "WorldArrival_%02d" % (world_index + 1)
	threshold.set_meta("region_zone", 0)
	threshold.position = Vector3(2.2, 0.0, -3.2)
	add_child(threshold)
	var title := Label3D.new()
	title.name = "WorldTitle"
	title.text = "WORLD %02d\\n%s" % [world_index + 1, world_names[world_index]]
	title.font_size = 44
	title.outline_size = 12
	title.modulate = world_colors[world_index]
	title.pixel_size = 0.008
	title.position = Vector3(0.0, 5.15, 0.0)
	title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	threshold.add_child(title)
	var stone := _region_color(0, -0.45)
	var post_mesh := _pillar_mesh(0.3, 3.3)
	_add_region_piece(threshold, post_mesh, stone, Vector3(-1.75, 1.65, 0.0))
	_add_region_piece(threshold, post_mesh, stone, Vector3(1.75, 1.65, 0.0))
	_add_region_piece(
		threshold, _beam_mesh(3.9, 0.28), stone.darkened(0.08), Vector3(-0.12, 3.18, 0.0), -0.035
	)
	_add_region_piece(
		threshold, _beam_mesh(0.72, 0.22), stone.lightened(0.06), Vector3(1.72, 3.08, 0.02), 0.24
	)
	match world_index:
		0: # A leaning shard breaks the gate's intact line.
			_add_region_piece(threshold, _beam_mesh(0.42, 1.8), world_colors[0], Vector3(1.95, 2.0, 0.12), 0.22)
		1: # Ice crystals replace the familiar stone lintel silhouette.
			for side in [-1.0, 1.0]:
				_add_region_piece(threshold, _crystal_mesh(0.42, 3.8), world_colors[1], Vector3(side * 2.3, 1.9, 0.08))
		2: # A hot, triple-spire crown announces the kiln world.
			for i in 3:
				var spike := _crystal_mesh(0.36, 1.7 + float(i % 2) * 0.8)
				_add_region_piece(threshold, spike, world_colors[2], Vector3(float(i - 1) * 0.55, 3.65, 0.08))
		3: # Living canopy: trunk, angled boughs, and broad leaf clusters.
			_add_region_piece(threshold, _pillar_mesh(0.24, 2.3), world_colors[3].darkened(0.25), Vector3(0.0, 4.0, 0.1))
			for side in [-1.0, 1.0]:
				_add_region_piece(threshold, _beam_mesh(1.5, 0.18), world_colors[3].darkened(0.18), Vector3(side * 0.55, 4.45, 0.1), side * -0.55)
				var leaf := SphereMesh.new()
				leaf.radius = 0.62
				leaf.height = 1.05
				_add_region_piece(threshold, leaf, world_colors[3], Vector3(side * 0.9, 4.85, 0.1))
		4: # A submerged, broken halo frames the deepest descent.
			_add_region_piece(threshold, _beam_mesh(4.5, 0.22), world_colors[4], Vector3(0.0, 4.1, 0.1), 0.08)
			_add_region_piece(threshold, _crystal_mesh(0.48, 2.2), world_colors[4].lightened(0.22), Vector3(0.0, 4.85, 0.1))


func _build_region_landmarks() -> void:
	## Each 3-screen palette zone gets one distinct silhouette in the far layer:
	## broken ruin, crystal grove, twin desert obelisks, then a drowned arch.
	for zone in 4:
		var landmark := Node3D.new()
		landmark.name = "RegionLandmark_%d" % zone
		landmark.set_meta("region_zone", zone)
		landmark.position = Vector3(zone_start(zone) + 21.0, 0.0, -1.8)
		add_child(landmark)
		var primary := _region_color(zone, -0.30)
		if show_landmark_story_details:
			_build_hanging_banner(landmark, primary, zone)
		match zone:
			0:
				_add_region_piece(landmark, _pillar_mesh(0.5, 4.4), primary, Vector3(-1.6, 2.2, 0))
				_add_region_piece(
					landmark, _pillar_mesh(0.42, 3.2), primary.lightened(0.12), Vector3(1.5, 1.6, 0)
				)
				_add_region_piece(
					landmark, _beam_mesh(3.4, 0.34), primary.darkened(0.08), Vector3(-0.05, 4.1, 0)
				)
			1:
				for i in 3:
					var h := 2.8 + float((i * 2) % 3) * 0.85
					_add_region_piece(
						landmark,
						_crystal_mesh(0.52, h),
						primary.lightened(float(i) * 0.08),
						Vector3(float(i - 1) * 0.9, h * 0.5, 0)
					)
			2:
				# Keep the desert gateway as a secondary skyline accent: shorter,
				# slightly irregular supports leave the shrine and player dominant.
				_add_region_piece(landmark, _pillar_mesh(0.52, 3.8), primary, Vector3(-1.0, 1.9, 0))
				_add_region_piece(
					landmark,
					_pillar_mesh(0.46, 3.05),
					primary.lightened(0.08),
					Vector3(1.15, 1.52, 0)
				)
				_add_region_piece(
					landmark,
					_beam_mesh(2.45, 0.34),
					primary.darkened(0.12),
					Vector3(0.05, 3.62, 0),
					-0.045
				)
			3:
				_add_region_piece(landmark, _pillar_mesh(0.34, 4.6), primary, Vector3(-1.2, 2.3, 0))
				_add_region_piece(landmark, _pillar_mesh(0.34, 4.6), primary, Vector3(1.2, 2.3, 0))
				# Broad battered feet and narrow impost blocks make the opening
				# read as a supported stone arch, not two freestanding cylinders.
				for side in [-1.0, 1.0]:
					_add_region_piece(
						landmark,
						_beam_mesh(0.88, 0.3),
						primary.darkened(0.16),
						Vector3(side * 1.2, 0.16, 0.02)
					)
					_add_region_piece(
						landmark,
						_beam_mesh(0.7, 0.18),
						primary.lightened(0.08),
						Vector3(side * 1.2, 4.44, 0.015)
					)
				# A broken pointed crown replaces the single flat lintel: the two
				# sloped stones meet at a chipped keystone, giving the drowned arch
				# a silhouette that reads as architecture rather than a blue box.
				_add_region_piece(
					landmark,
					_beam_mesh(1.72, 0.24),
					primary.lightened(0.12),
					Vector3(-0.62, 4.68, 0),
					0.28
				)
				_add_region_piece(
					landmark,
					_beam_mesh(1.72, 0.24),
					primary.lightened(0.12),
					Vector3(0.62, 4.68, 0),
					-0.28
				)
				_add_region_piece(
					landmark,
					_beam_mesh(0.34, 0.34),
					primary.lightened(0.2),
					Vector3(0.0, 4.91, 0.02),
					PI * 0.25
				)
				# A narrow dark split on one crown stone breaks the otherwise
				# too-perfect symmetry of the restored-looking peak.
				_add_region_piece(
					landmark,
					_beam_mesh(0.28, 0.035),
					primary.darkened(0.38),
					Vector3(0.67, 4.82, 0.27),
					-0.28
				)
		if show_landmark_story_details:
			_build_landmark_vignette(landmark, zone, primary)
			if zone == 0 or zone == 2:
				_add_ambient_debris(landmark, primary)
				_build_broken_statue(landmark, primary, zone)


func _build_world_silhouettes() -> void:
	## A repeating background motif gives each world a second recognition cue
	## beyond its entry gate. These non-colliding forms sit behind the route and
	## remain visible as the camera moves through each biome.
	var world_index := clampi(floori(float(route_profile) / 5.0), 0, 4)
	var palettes: Array[Color] = [
		Color(0.38, 0.58, 0.56), Color(0.48, 0.78, 1.0), Color(0.95, 0.37, 0.18),
		Color(0.35, 0.72, 0.36), Color(0.42, 0.36, 0.88)
	]
	for zone in 4:
		var setpiece := Node3D.new()
		setpiece.name = "WorldSilhouette_%02d_%d" % [world_index + 1, zone + 1]
		setpiece.set_meta("region_zone", zone)
		setpiece.position = Vector3(zone_start(zone) + 8.0, 0.0, -4.1)
		add_child(setpiece)
		var tint := palettes[world_index]
	match world_index:
		0: # Staggered, broken road markers.
			_add_region_piece(setpiece, _pillar_mesh(0.38, 3.0), tint, Vector3(-1.0, 1.5, 0.0), 0.12)
			_add_region_piece(setpiece, _pillar_mesh(0.28, 4.2), tint.darkened(0.18), Vector3(1.0, 2.1, 0.0), -0.08)
			_add_region_piece(setpiece, _beam_mesh(2.0, 0.18), tint, Vector3(0.15, 3.7, 0.0), 0.24)
		1: # A cold crystal stand, with three sharp spires.
			for i in 3:
				var height := 2.8 + float((i + zone) % 3) * 0.8
				_add_region_piece(setpiece, _crystal_mesh(0.42, height), tint.lightened(float(i) * 0.05), Vector3(float(i - 1) * 0.72, height * 0.5, 0.0))
		2: # Kiln stacks and a cinder plume.
			for side in [-1.0, 1.0]:
				_add_region_piece(setpiece, _pillar_mesh(0.42, 2.6), tint.darkened(0.24), Vector3(side * 0.9, 1.3, 0.0))
			var ember := SphereMesh.new()
			ember.radius = 0.5
			ember.height = 1.7
			_add_region_piece(setpiece, ember, tint, Vector3(0.0, 3.1, 0.0))
		3: # Layered canopy silhouettes.
			_add_region_piece(setpiece, _pillar_mesh(0.28, 3.4), tint.darkened(0.28), Vector3(0.0, 1.7, 0.0))
			for side in [-1.0, 1.0]:
				var canopy := SphereMesh.new()
				canopy.radius = 1.05
				canopy.height = 1.5
				_add_region_piece(setpiece, canopy, tint, Vector3(side * 0.9, 3.2, 0.0))
		4: # Deep-sea beacon rings and dark drowned posts.
			for side in [-1.0, 1.0]:
				_add_region_piece(setpiece, _pillar_mesh(0.32, 3.2), tint.darkened(0.24), Vector3(side * 1.25, 1.6, 0.0))
			var halo := TorusMesh.new()
			halo.inner_radius = 0.52
			halo.outer_radius = 0.68
			halo.rings = 12
			halo.ring_segments = 8
			_add_region_piece(setpiece, halo, tint.lightened(0.12), Vector3(0.0, 3.3, 0.0))


func _build_landmark_vignette(parent: Node3D, zone: int, tint: Color) -> void:
	## One small, distinct story silhouette per region, set behind the main
	## landmark so it enriches the skyline without competing with the play lane.
	var stone := StandardMaterial3D.new()
	stone.albedo_color = tint.darkened(0.18).lerp(Color(0.25, 0.26, 0.26), 0.28)
	stone.albedo_texture = REGION_STONE_TEXTURES[zone]
	stone.roughness = 0.96
	var metal := StandardMaterial3D.new()
	metal.albedo_color = tint.darkened(0.36).lerp(Color(0.31, 0.27, 0.2), 0.45)
	metal.metallic = 0.42
	metal.roughness = 0.82
	match zone:
		0:
			# A broken aqueduct span sits on two squat pylons; one end has fallen.
			for side in [-1.0, 1.0]:
				var pier := CylinderMesh.new()
				pier.top_radius = 0.2
				pier.bottom_radius = 0.29
				pier.height = 2.7 if side < 0.0 else 2.1
				pier.radial_segments = 7
				_add_landmark_detail(
					parent, pier, stone, Vector3(-4.2 + side * 1.05, pier.height * 0.5, -0.45)
				)
			var span := BoxMesh.new()
			span.size = Vector3(2.05, 0.25, 0.34)
			_add_landmark_detail(parent, span, stone, Vector3(-4.15, 2.55, -0.45))
			var fallen := BoxMesh.new()
			fallen.size = Vector3(0.95, 0.18, 0.32)
			var fallen_piece := MeshInstance3D.new()
			fallen_piece.mesh = fallen
			fallen_piece.material_override = stone
			fallen_piece.position = Vector3(-5.55, 1.05, -0.38)
			fallen_piece.rotation.z = -0.38
			fallen_piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(fallen_piece)
		1:
			# A broken observatory instrument: a tilted ring and short radial arms.
			var ring := TorusMesh.new()
			ring.inner_radius = 0.78
			ring.outer_radius = 0.88
			var instrument := MeshInstance3D.new()
			instrument.mesh = ring
			instrument.material_override = metal
			instrument.position = Vector3(2.9, 2.7, -0.38)
			instrument.rotation = Vector3(PI * 0.5, 0.18, 0.12)
			instrument.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(instrument)
			for arm_index in 3:
				var arm := BoxMesh.new()
				arm.size = Vector3(1.55, 0.045, 0.055)
				var spoke := MeshInstance3D.new()
				spoke.mesh = arm
				spoke.material_override = metal
				spoke.position = instrument.position
				spoke.rotation.z = float(arm_index) * PI / 3.0 - 0.35
				spoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				parent.add_child(spoke)
			var hub := SphereMesh.new()
			hub.radius = 0.13
			hub.height = 0.26
			_add_landmark_detail(parent, hub, metal, instrument.position)
		2:
			# A half-collapsed desert gateway lies low against the skyline, with
			# its lintel slumped into the sand rather than standing pristine.
			var post := BoxMesh.new()
			post.size = Vector3(0.32, 2.35, 0.28)
			_add_landmark_detail(parent, post, stone, Vector3(-3.7, 1.15, -0.42))
			var leaning := BoxMesh.new()
			leaning.size = Vector3(0.3, 1.85, 0.28)
			var lean_piece := MeshInstance3D.new()
			lean_piece.mesh = leaning
			lean_piece.material_override = stone
			lean_piece.position = Vector3(-1.65, 0.88, -0.4)
			lean_piece.rotation.z = -0.22
			lean_piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(lean_piece)
			var lintel := BoxMesh.new()
			lintel.size = Vector3(2.2, 0.22, 0.31)
			var lintel_piece := MeshInstance3D.new()
			lintel_piece.mesh = lintel
			lintel_piece.material_override = stone
			lintel_piece.position = Vector3(-2.55, 2.25, -0.4)
			lintel_piece.rotation.z = -0.24
			lintel_piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(lintel_piece)
		3:
			# A tarnished bell hangs in the drowned arch as a quiet remnant of use.
			var chain := CylinderMesh.new()
			chain.top_radius = 0.022
			chain.bottom_radius = 0.022
			chain.height = 0.82
			_add_landmark_detail(parent, chain, metal, Vector3(0.0, 3.52, -0.36))
			var bell := CylinderMesh.new()
			bell.top_radius = 0.12
			bell.bottom_radius = 0.3
			bell.height = 0.44
			bell.radial_segments = 9
			_add_landmark_detail(parent, bell, metal, Vector3(0.0, 2.92, -0.34))
			var clapper := SphereMesh.new()
			clapper.radius = 0.08
			clapper.height = 0.16
			_add_landmark_detail(parent, clapper, metal, Vector3(0.0, 2.62, -0.33))


func _build_broken_statue(parent: Node3D, tint: Color, zone: int) -> void:
	## Two regional relic statues: deliberately incomplete silhouettes, not solid
	## gameplay objects. The missing arms and broken base tell the story at a glance.
	var statue := Node3D.new()
	statue.name = "BrokenSentinel_%d" % zone
	statue.position = Vector3(2.5, 0.0, 0.18)
	parent.add_child(statue)
	var stone := StandardMaterial3D.new()
	stone.albedo_color = tint.lightened(0.16)
	stone.roughness = 0.96
	stone.metallic = 0.02
	var dark_stone := StandardMaterial3D.new()
	dark_stone.albedo_color = tint.darkened(0.18)
	dark_stone.roughness = 1.0
	var base := BoxMesh.new()
	base.size = Vector3(1.25, 0.24, 0.55)
	_add_landmark_detail(statue, base, dark_stone, Vector3(0.0, 0.12, 0.0))
	var torso := CylinderMesh.new()
	torso.top_radius = 0.36
	torso.bottom_radius = 0.5
	torso.height = 1.25
	torso.radial_segments = 7
	torso.rings = 2
	_add_landmark_detail(statue, torso, stone, Vector3(0.0, 0.86, 0.0))
	var head := SphereMesh.new()
	head.radius = 0.34
	head.height = 0.64
	var head_piece := MeshInstance3D.new()
	head_piece.mesh = head
	head_piece.material_override = stone
	head_piece.position = Vector3(0.0, 1.88, 0.0)
	head_piece.scale = Vector3(0.9, 1.15, 0.72)
	statue.add_child(head_piece)
	var shoulder := BoxMesh.new()
	shoulder.size = Vector3(0.92, 0.22, 0.44)
	_add_landmark_detail(statue, shoulder, stone, Vector3(0.0, 1.48, 0.0))
	var arm := CylinderMesh.new()
	arm.top_radius = 0.09
	arm.bottom_radius = 0.14
	arm.height = 0.82
	arm.radial_segments = 6
	var arm_piece := MeshInstance3D.new()
	arm_piece.mesh = arm
	arm_piece.material_override = stone
	arm_piece.position = Vector3(-0.57, 1.13, 0.0)
	arm_piece.rotation.z = -0.45
	statue.add_child(arm_piece)
	var broken_arm := CylinderMesh.new()
	broken_arm.top_radius = 0.055
	broken_arm.bottom_radius = 0.12
	broken_arm.height = 0.42
	broken_arm.radial_segments = 5
	var broken_piece := MeshInstance3D.new()
	broken_piece.mesh = broken_arm
	broken_piece.material_override = dark_stone
	broken_piece.position = Vector3(0.61, 0.96, 0.02)
	broken_piece.rotation.z = 0.68
	statue.add_child(broken_piece)
	var crack := BoxMesh.new()
	crack.size = Vector3(0.24, 0.025, 0.025)
	var crack_piece := MeshInstance3D.new()
	crack_piece.mesh = crack
	crack_piece.material_override = dark_stone
	crack_piece.position = Vector3(0.13, 1.91, 0.245)
	crack_piece.rotation.z = -0.38
	statue.add_child(crack_piece)


func _build_hanging_banner(parent: Node3D, tint: Color, zone: int) -> void:
	var chain := MeshInstance3D.new()
	var chain_mesh := CylinderMesh.new()
	chain_mesh.top_radius = 0.018
	chain_mesh.bottom_radius = 0.018
	chain_mesh.height = 0.72
	chain.mesh = chain_mesh
	var chain_material := StandardMaterial3D.new()
	chain_material.albedo_color = Color(0.24, 0.22, 0.2)
	chain_material.metallic = 0.35
	chain_material.roughness = 0.72
	chain.material_override = chain_material
	chain.position = Vector3(0.0, 4.75, 0.1)
	parent.add_child(chain)
	var cloth := Node3D.new()
	cloth.name = "WornBanner_%d" % zone
	cloth.set_script(BANNER_SWAY_SCRIPT)
	cloth.set("phase", float(zone) * 1.4)
	cloth.position = Vector3(0.0, 4.15, 0.12)
	parent.add_child(cloth)
	var panel := MeshInstance3D.new()
	var panel_mesh := BoxMesh.new()
	panel_mesh.size = Vector3(0.78, 0.82, 0.035)
	panel.mesh = panel_mesh
	var fabric := StandardMaterial3D.new()
	# Keep the cloth weathered and low-chroma; bright, clean pennants made
	# the ruins feel celebratory instead of abandoned.
	var worn_cloth := tint.darkened(0.12).lerp(Color(0.31, 0.29, 0.26), 0.32)
	fabric.albedo_color = worn_cloth
	fabric.roughness = 1.0
	panel.material_override = fabric
	cloth.add_child(panel)
	var fray_material := StandardMaterial3D.new()
	fray_material.albedo_color = worn_cloth.darkened(0.24)
	fray_material.roughness = 1.0
	for fray_index in 3:
		var torn_strip := MeshInstance3D.new()
		var torn_mesh := BoxMesh.new()
		var strip_width := 0.17
		var strip_height: float = [0.18, 0.31, 0.22][fray_index]
		torn_mesh.size = Vector3(strip_width, strip_height, 0.012)
		torn_strip.mesh = torn_mesh
		torn_strip.material_override = fray_material
		torn_strip.position = Vector3(
			-0.25 + float(fray_index) * 0.25, -0.41 - strip_height * 0.42, 0.026
		)
		torn_strip.rotation.z = [-0.12, 0.08, -0.16][fray_index]
		cloth.add_child(torn_strip)
	for stripe_index in 2:
		var stripe := MeshInstance3D.new()
		var stripe_mesh := BoxMesh.new()
		stripe_mesh.size = Vector3(0.12, 0.77, 0.044)
		stripe.mesh = stripe_mesh
		var stripe_material := StandardMaterial3D.new()
		stripe_material.albedo_color = tint.darkened(0.28)
		stripe_material.roughness = 1.0
		stripe.material_override = stripe_material
		stripe.position.x = -0.2 + float(stripe_index) * 0.4
		cloth.add_child(stripe)
	var sigil := MeshInstance3D.new()
	sigil.name = "RegionalBannerSigil"
	var sigil_mesh := BoxMesh.new()
	sigil_mesh.size = Vector3(0.2, 0.2, 0.052)
	sigil.mesh = sigil_mesh
	var sigil_material := StandardMaterial3D.new()
	sigil_material.albedo_color = tint.lightened(0.28) if zone % 2 == 0 else tint.darkened(0.24)
	sigil_material.roughness = 1.0
	sigil.material_override = sigil_material
	sigil.position = Vector3(0.0, -0.06, 0.035)
	sigil.rotation.z = PI * 0.25 if zone % 2 == 0 else 0.0
	cloth.add_child(sigil)
	var sigil_core := MeshInstance3D.new()
	var core_mesh := BoxMesh.new()
	core_mesh.size = Vector3(0.07, 0.07, 0.065)
	sigil_core.mesh = core_mesh
	sigil_core.material_override = sigil_material
	sigil_core.position = Vector3(0.0, -0.06, 0.065)
	cloth.add_child(sigil_core)


func _add_ambient_debris(parent: Node3D, tint: Color) -> void:
	var debris := CPUParticles3D.new()
	debris.name = "FallingRuinDust"
	debris.position.y = 5.1
	debris.amount = 3
	debris.lifetime = 3.2
	debris.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	debris.emission_box_extents = Vector3(1.0, 1.5, 0.12)
	debris.direction = Vector3(0.05, -1.0, 0.0)
	debris.spread = 9.0
	debris.initial_velocity_min = 0.08
	debris.initial_velocity_max = 0.28
	debris.gravity = Vector3(0.0, -0.18, 0.0)
	debris.scale_amount_min = 0.025
	debris.scale_amount_max = 0.06
	var fleck := BoxMesh.new()
	fleck.size = Vector3(0.055, 0.075, 0.04)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(tint, 0.52)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fleck.material = material
	debris.mesh = fleck
	parent.add_child(debris)
	debris.emitting = true


func _build_platform_masonry() -> void:
	## Turn the exposed platform faces into deliberate courses of old fortress
	## stone. These are purely visual overlays; the original collision stays intact.
	var joint_material := StandardMaterial3D.new()
	joint_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	joint_material.albedo_color = Color(0.025, 0.035, 0.06)
	var band_material := StandardMaterial3D.new()
	band_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	band_material.albedo_color = Color(0.085, 0.12, 0.19)
	band_material.emission_enabled = true
	band_material.emission = Color(0.012, 0.028, 0.07)
	band_material.emission_energy_multiplier = 0.3
	var raised_stone_materials: Array[StandardMaterial3D] = []
	for region in 4:
		var stone_color := _region_color(region, -0.58)
		var regional_stone := band_material.duplicate() as StandardMaterial3D
		regional_stone.albedo_color = stone_color
		regional_stone.albedo_texture = REGION_STONE_TEXTURES[region]
		regional_stone.emission = stone_color * 0.09
		raised_stone_materials.append(regional_stone)
	for span in _spans:
		var x0 := float(span["x0"])
		var x1 := float(span["x1"])
		var width := x1 - x0
		if width < 2.4:
			continue
		var top := float(span["top"])
		var center_z := 0.45 + SLAB_SIZE_Z * 0.5 + 0.022
		# A thin worn cap and darker footing give the platform a built-stone edge.
		_add_facade_piece(
			band_material,
			Vector3((x0 + x1) * 0.5, top - 0.055, center_z),
			Vector3(width, 0.065, 0.035)
		)
		_add_facade_piece(
			joint_material,
			Vector3((x0 + x1) * 0.5, top - 1.11, center_z),
			Vector3(width, 0.045, 0.035)
		)
		# Vertical joints divide long faces into large masonry blocks, avoiding
		# tiny noisy lines on narrow stepping stones.
		var joint_count := int(floor(width / facade_joint_spacing))
		for joint_index in range(1, joint_count):
			var x := x0 + width * float(joint_index) / float(joint_count)
			_add_facade_piece(
				joint_material,
				Vector3(x, top - 0.59, center_z + 0.002),
				Vector3(0.045, 1.04, 0.038)
			)
		# Optional facade accents add a richer masonry pass. Off by default so
		# the continuous wall reads as one calm foundation beneath the route.
		if show_facade_accents and width > 7.0:
			for inset_index in 2:
				var t := 0.28 if inset_index == 0 else 0.72
				var inset := MeshInstance3D.new()
				inset.name = "FortressFaceStone"
				var mesh := BoxMesh.new()
				mesh.size = Vector3(0.68, 0.22, 0.018)
				inset.mesh = mesh
				inset.material_override = band_material
				inset.position = Vector3(lerpf(x0, x1, t), top - 0.38, center_z + 0.025)
				add_child(inset)
			# Break the perfectly square platform corners with small angled
			# scars on the exposed face. These remain shallow visual overlays.
			for chip_index in 2:
				var chip := MeshInstance3D.new()
				chip.name = "WornPlatformCorner"
				var chip_mesh := BoxMesh.new()
				chip_mesh.size = Vector3(0.34, 0.16, 0.024)
				chip.mesh = chip_mesh
				chip.material_override = joint_material
				var side := -1.0 if chip_index == 0 else 1.0
				chip.position = Vector3(
					(x0 + x1) * 0.5 + side * (width * 0.5 - 0.24), top - 0.2, center_z + 0.028
				)
				chip.rotation.z = side * 0.42
				chip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(chip)
			# Stagger shallow projecting stones across two courses so the
			# facade reads as laid masonry, not an engraved square grid.
			for course_index in 2:
				var blocks_in_course := 2 if course_index == 0 else 3
				for block_index in blocks_in_course:
					var face_stone := MeshInstance3D.new()
					face_stone.name = "RaisedMasonryCourse"
					var face_mesh := BoxMesh.new()
					var width_factor := 0.9 if (block_index + course_index) % 2 == 0 else 1.08
					var block_width := (
						minf(1.05, width / float(blocks_in_course) * 0.62) * width_factor
					)
					face_mesh.size = Vector3(block_width, 0.16, 0.045)
					face_stone.mesh = face_mesh
					var platform_zone := zone_at((x0 + x1) * 0.5)
					face_stone.material_override = (
						band_material
						if (block_index + course_index) % 2 == 0
						else raised_stone_materials[platform_zone]
					)
					var fraction := (float(block_index) + 0.5) / float(blocks_in_course)
					if course_index == 1:
						fraction += 0.025
					var course_y := top - (0.68 if course_index == 0 else 0.88)
					face_stone.position = Vector3(
						lerpf(x0, x1, fraction), course_y, center_z + 0.04
					)
					face_stone.rotation.z = (
						-0.018 if (block_index + course_index) % 2 == 0 else 0.018
					)
					face_stone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					add_child(face_stone)


func _add_facade_piece(material: Material, at: Vector3, dimensions: Vector3) -> void:
	var piece := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	piece.mesh = mesh
	piece.material_override = material
	piece.position = at
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(piece)


func _build_region_ground_detail() -> void:
	## Subtle region-coded surface stains: moss, frost, ochre dust and algae.
	## Kept sparse and dark enough that they never compete with actors or pickups.
	for zone in 4:
		var selected: Dictionary = {}
		var widest := 0.0
		for span in _spans:
			var center := (float(span["x0"]) + float(span["x1"])) * 0.5
			var width := float(span["x1"]) - float(span["x0"])
			if zone_at(center) == zone and width > maxf(widest, 9.0):
				widest = width
				selected = span
		if selected.is_empty():
			continue
		var x0 := float(selected["x0"])
		var x1 := float(selected["x1"])
		var top := float(selected["top"])
		for mark_index in 2:
			var mark := MeshInstance3D.new()
			mark.name = "RegionGroundStain_%d_%d" % [zone, mark_index]
			var stain := CylinderMesh.new()
			stain.top_radius = 0.17 + float(mark_index) * 0.035
			stain.bottom_radius = 0.24 + float(mark_index) * 0.03
			stain.height = 0.018
			mark.mesh = stain
			var material := StandardMaterial3D.new()
			material.albedo_color = _region_color(zone, -0.58)
			material.roughness = 1.0
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mark.material_override = material
			var fraction := 0.28 if mark_index == 0 else 0.73
			mark.position = Vector3(
				lerpf(x0, x1, fraction), top + 0.014, 0.24 if mark_index == 0 else 0.68
			)
			mark.rotation.y = float(zone * 3 + mark_index) * 0.42
			add_child(mark)
		# A pair of hairline fractures adds wear without making the surface
		# busy or suggesting a gap in the collision.
		for crack_index in 2:
			var crack := MeshInstance3D.new()
			var crack_mesh := BoxMesh.new()
			crack_mesh.size = Vector3(0.36 - float(crack_index) * 0.08, 0.012, 0.018)
			crack.mesh = crack_mesh
			var crack_material := StandardMaterial3D.new()
			crack_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			crack_material.albedo_color = Color(0.045, 0.065, 0.085, 1.0)
			crack.material_override = crack_material
			crack.position = Vector3(
				x0 + (x1 - x0) * (0.46 + 0.025 * crack_index),
				top + 0.024,
				0.43 + 0.08 * crack_index
			)
			crack.rotation.y = 0.18 * (zone + crack_index + 1)
			add_child(crack)


func _build_region_thresholds() -> void:
	## Thin inlaid bands mark the palette shifts without creating a raised lip.
	for zone in range(1, 4):
		var x := zone_start(zone)
		if not is_solid_at(x):
			continue
		var top := ground_height_at(x)
		var band := MeshInstance3D.new()
		band.name = "RegionThreshold_%d" % zone
		var band_mesh := BoxMesh.new()
		band_mesh.size = Vector3(0.14, 0.012, 0.74)
		band.mesh = band_mesh
		var band_material := StandardMaterial3D.new()
		band_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		band_material.albedo_color = Color(_region_color(zone), 0.42)
		band_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		band.material_override = band_material
		band.position = Vector3(x, top + 0.012, FLOOR_Z)
		band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(band)
		for mark_index in 3:
			var inlay := MeshInstance3D.new()
			var inlay_mesh := BoxMesh.new()
			inlay_mesh.size = Vector3(0.07, 0.016, 0.035)
			inlay.mesh = inlay_mesh
			inlay.material_override = band_material
			inlay.position = Vector3(x, top + 0.019, FLOOR_Z - 0.2 + float(mark_index) * 0.2)
			inlay.rotation.y = PI * 0.25 if mark_index == 1 else 0.0
			inlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(inlay)


func _build_arena_runes() -> void:
	## Low-contrast circles under the arena arches give each fight space a
	## readable boundary and tie the floor to the distant rune markers.
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.11, 0.22, 0.31, 0.44)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.emission_enabled = true
	material.emission = Color(0.025, 0.09, 0.14)
	var arena_tints: Array[Color] = [
		Color(0.26, 0.56, 0.82), Color(0.33, 0.68, 0.78), Color(0.78, 0.43, 0.22)
	]
	for arena_index in 3:
		var arena_material := material.duplicate() as StandardMaterial3D
		arena_material.albedo_color = Color(arena_tints[arena_index], 0.38)
		arena_material.emission = arena_tints[arena_index] * 0.22
		var x := 37.5 + float(arena_index) * 40.0
		var ring := MeshInstance3D.new()
		ring.name = "ArenaRuneRing_%02d" % arena_index
		ring.add_to_group("arena_marks")
		ring.set_meta("arena_index", arena_index)
		var ring_radius: float = [3.12, 3.3, 3.42][arena_index]
		var torus := TorusMesh.new()
		torus.inner_radius = ring_radius
		torus.outer_radius = ring_radius + 0.045
		ring.mesh = torus
		ring.material_override = arena_material
		ring.position = Vector3(x, ground_height_at(x) + 0.022, 0.45)
		add_child(ring)
		var mark_count: int = [3, 5, 4][arena_index]
		for rune_index in mark_count:
			var rune := MeshInstance3D.new()
			var mark := BoxMesh.new()
			mark.size = Vector3(0.18 + float(arena_index % 2) * 0.035, 0.014, 0.05)
			rune.mesh = mark
			rune.material_override = arena_material
			var angle := TAU * float(rune_index) / float(mark_count)
			rune.position = Vector3(
				x + cos(angle) * (ring_radius - 0.24),
				ground_height_at(x) + 0.032,
				0.45 + sin(angle) * 0.8
			)
			rune.rotation.y = angle
			add_child(rune)


func _build_portal_guide_lights() -> void:
	## A few restrained pools of teal light make the last platforms lead the
	## eye toward the gate without brightening the whole corridor.
	var positions: Array[float] = [149.1, 151.1, 154.8, 159.1, 163.3, 166.0]
	for i in positions.size():
		var x := positions[i]
		if not is_solid_at(x):
			continue
		var lamp := GUIDE_LIGHT_SCRIPT.new() as GuideLight
		lamp.name = "PortalGuideLight_%02d" % i
		lamp.add_to_group("exit_guides")
		lamp.base_energy = 0.2 + float(i % 2) * 0.035
		lamp.phase = float(i) * 0.72
		lamp.light_color = Color(0.22, 0.72, 0.84)
		lamp.omni_range = 3.3
		lamp.omni_attenuation = 1.6
		lamp.position = Vector3(x, ground_height_at(x) + 0.24, 0.48)
		add_child(lamp)


func set_exit_guidance(active: bool) -> void:
	## Brighten the authored route lights when the next goal becomes actionable.
	## This turns atmospheric dressing into a diegetic wayfinding cue.
	for child in get_children():
		if child is GuideLight and child.is_in_group("exit_guides"):
			child.set_goal_active(active)


func _build_story_remnants() -> void:
	## Small offerings and broken weapons make the route feel travelled rather
	## than freshly assembled. One cluster per region, off the centre lane.
	for zone in 4:
		var selected: Dictionary = {}
		var widest := 0.0
		for span in _spans:
			var center := (float(span["x0"]) + float(span["x1"])) * 0.5
			var width := float(span["x1"]) - float(span["x0"])
			if zone_at(center) == zone and width > maxf(widest, 7.0):
				widest = width
				selected = span
		if selected.is_empty():
			continue
		var x := lerpf(float(selected["x0"]), float(selected["x1"]), 0.68)
		var metal_tint := _region_color(zone)
		var remnant := Node3D.new()
		remnant.set_script(STORY_REMNANT_SCRIPT)
		remnant.name = "RoadsideOffering_%d" % zone
		remnant.position = Vector3(x, float(selected["top"]) + 0.025, 0.32)
		_remnant_box(
			remnant, Vector3(0.58, 0.035, 0.055), Vector3(0.03, 0.035, 0.0), metal_tint, 0.08
		)
		_remnant_box(
			remnant,
			Vector3(0.22, 0.055, 0.07),
			Vector3(-0.38, 0.025, 0.0),
			Color(0.25, 0.16, 0.11),
			0.0
		)
		_remnant_box(
			remnant,
			Vector3(0.07, 0.19, 0.08),
			Vector3(-0.25, 0.035, 0.0),
			metal_tint.lightened(0.16),
			0.0
		)
		_remnant_box(
			remnant,
			Vector3(0.21, 0.028, 0.05),
			Vector3(0.52, 0.025, 0.02),
			metal_tint.darkened(0.24),
			-0.12
		)
		var token := MeshInstance3D.new()
		var token_mesh := CylinderMesh.new()
		token_mesh.top_radius = 0.09
		token_mesh.bottom_radius = 0.11
		token_mesh.height = 0.035
		token.mesh = token_mesh
		var token_material := StandardMaterial3D.new()
		token_material.albedo_color = Color(0.62, 0.42, 0.17)
		token_material.metallic = 0.46
		token_material.roughness = 0.52
		token_material.emission_enabled = true
		token_material.emission = Color(0.18, 0.09, 0.025)
		token.material_override = token_material
		token.name = "OfferingToken"
		token.position = Vector3(-0.62, 0.02, 0.12)
		remnant.add_child(token)
		_add_region_relic(remnant, zone)
		add_child(remnant)


func _add_region_relic(parent: Node3D, zone: int) -> void:
	## A small, distinct remnant makes each offering cluster belong to its biome.
	var relic := MeshInstance3D.new()
	relic.name = "RegionalRelic"
	var material := StandardMaterial3D.new()
	material.roughness = 0.82
	material.albedo_color = [
		Color(0.42, 0.36, 0.27),
		Color(0.34, 0.58, 0.68),
		Color(0.5, 0.31, 0.18),
		Color(0.22, 0.48, 0.44)
	][zone]
	var at := Vector3(0.92, 0.08, 0.18)
	match zone:
		0:
			var bowl := CylinderMesh.new()
			bowl.top_radius = 0.18
			bowl.bottom_radius = 0.1
			bowl.height = 0.14
			bowl.radial_segments = 7
			relic.mesh = bowl
		1:
			relic.mesh = _crystal_mesh(0.18, 0.38)
			at.y = 0.2
		2:
			var urn := SphereMesh.new()
			urn.radius = 0.16
			urn.height = 0.3
			relic.mesh = urn
			relic.scale = Vector3(1.0, 1.2, 0.72)
		3:
			var shell := TorusMesh.new()
			shell.inner_radius = 0.1
			shell.outer_radius = 0.18
			relic.mesh = shell
			relic.rotation.x = PI * 0.5
	relic.material_override = material
	relic.position = at
	parent.add_child(relic)


func _remnant_box(
	parent: Node3D, dimensions: Vector3, at: Vector3, color: Color, angle: float
) -> void:
	var piece := MeshInstance3D.new()
	var remnant_mesh := BoxMesh.new()
	remnant_mesh.size = dimensions
	piece.mesh = remnant_mesh
	var remnant_material := StandardMaterial3D.new()
	remnant_material.albedo_color = color
	remnant_material.roughness = 0.82
	remnant_material.metallic = 0.24 if color.b > color.r else 0.06
	piece.material_override = remnant_material
	piece.position = at
	piece.rotation.z = angle
	parent.add_child(piece)


func _build_ambient_motes() -> void:
	var drifts: Array[float] = [0.16, 0.3, 0.12, 0.23]
	var pulses: Array[float] = [1.1, 2.3, 0.8, 1.7]
	var sizes: Array[float] = [0.85, 1.2, 0.72, 1.05]
	for i in 12:
		var region := floori(float(i) / 3.0)
		var mote := AMBIENT_MOTE_SCRIPT.new() as AmbientMote
		mote.name = "DistantMote_%02d" % i
		mote.tint = _region_color(region, 0.48)
		mote.drift_rate = drifts[region]
		mote.pulse_rate = pulses[region]
		mote.mote_size = sizes[region]
		mote.phase = float(i) * 1.73
		mote.position = Vector3(float(i) * 14.0 + 5.0, 2.7 + float(i % 4) * 0.78, -2.7)
		add_child(mote)


func _build_region_weather() -> void:
	## Each region gets a sparse weather signature: drifting ash, cold snow,
	## rising cinders, then slanted rain. Kept behind the actors and sparse enough
	## that jumps and hazards remain unobscured.
	var directions: Array[Vector3] = [
		Vector3(0.7, -0.12, 0.0),
		Vector3(0.18, -0.9, 0.0),
		Vector3(-0.12, 0.72, 0.0),
		Vector3(-0.48, -0.92, 0.0),
	]
	var gravities: Array[Vector3] = [
		Vector3(0.0, -0.025, 0.0),
		Vector3(0.0, -0.04, 0.0),
		Vector3(0.0, 0.12, 0.0),
		Vector3(0.0, -0.18, 0.0),
	]
	for zone in 4:
		var weather := CPUParticles3D.new()
		weather.name = ["DriftingAsh", "FallingSnow", "RisingCinders", "SlantedRain"][zone]
		weather.add_to_group("environment_particles")
		weather.set_meta("default_amount", 26 if zone != 3 else 34)
		weather.position = Vector3(zone_start(zone) + 21.25, 4.2, -1.35)
		weather.amount = 26 if zone != 3 else 34
		weather.lifetime = 8.0 if zone != 3 else 3.8
		weather.local_coords = true
		weather.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		weather.emission_box_extents = Vector3(21.1, 4.0, 0.24)
		weather.direction = directions[zone]
		weather.spread = 12.0 if zone != 3 else 4.0
		weather.gravity = gravities[zone]
		weather.initial_velocity_min = 0.08 if zone != 3 else 0.8
		weather.initial_velocity_max = 0.34 if zone != 3 else 1.35
		weather.scale_amount_min = 0.45 if zone != 1 else 0.8
		weather.scale_amount_max = 1.0 if zone != 1 else 1.5
		weather.visibility_aabb = AABB(Vector3(-23.0, -5.0, -1.0), Vector3(46.0, 10.0, 2.0))
		var fleck := SphereMesh.new()
		fleck.radius = 0.022 if zone != 1 else 0.032
		fleck.height = fleck.radius * 2.0
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(_region_color(zone, 0.24), 0.34)
		material.emission_enabled = zone == 2
		material.emission = Color(0.3, 0.08, 0.015)
		material.emission_energy_multiplier = 0.32
		fleck.material = material
		weather.mesh = fleck
		add_child(weather)


func _build_fog_banks() -> void:
	## Low-opacity smoke veils soften the lower horizon in two pockets per zone.
	for zone in 4:
		for bank_index in 2:
			var x := zone_start(zone) + 10.5 + float(bank_index) * 21.0
			var bank := FOG_BANK_SCRIPT.new() as FogBank
			bank.name = "RegionalFog_%d_%d" % [zone, bank_index]
			bank.tint = _region_color(zone, 0.2)
			bank.phase = float(zone * 2 + bank_index) * 1.7
			bank.drift = 0.045 + float((zone + bank_index) % 3) * 0.018
			bank.width = 1.7 if bank_index == 0 else 2.2
			bank.position = Vector3(x, ground_height_at(x) + 0.38, -1.65)
			add_child(bank)


func _pillar_mesh(radius: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius * 0.78
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 9
	mesh.rings = 3
	return mesh


func _crystal_mesh(radius: float, height: float) -> PrismMesh:
	var mesh := PrismMesh.new()
	mesh.size = Vector3(radius * 2.0, height, radius * 1.6)
	return mesh


func _beam_mesh(width: float, height: float) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(width, height, 0.52)
	return mesh


func _add_region_piece(
	parent: Node3D, mesh: PrimitiveMesh, color: Color, at: Vector3, tilt: float = 0.0
) -> void:
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	var region_piece_material := StandardMaterial3D.new()
	region_piece_material.albedo_color = color
	region_piece_material.roughness = 0.88
	region_piece_material.emission_enabled = true
	region_piece_material.emission = color * 0.08
	if mesh is BoxMesh or mesh is CylinderMesh:
		# Give the broad architecture a subdued masonry surface instead of
		# large fields of flat saturated color. Crystals keep their own material.
		var weathered_stone := color.darkened(0.08).lerp(Color(0.32, 0.34, 0.36), 0.24)
		region_piece_material.albedo_color = weathered_stone
		var texture_zone := clampi(int(parent.get_meta("region_zone", 0)), 0, 3)
		region_piece_material.albedo_texture = REGION_STONE_TEXTURES[texture_zone]
		region_piece_material.emission = weathered_stone * 0.025
	piece.material_override = region_piece_material
	piece.position = at
	piece.rotation.z = tilt
	parent.add_child(piece)


func _is_focal_space(x: float) -> bool:
	## Keep a modest clear pocket around each decision point and combat room.
	## The check only filters decorative props; platforms and triggers are untouched.
	var shrine_root := get_node_or_null("Shrines") as Node3D
	if shrine_root != null:
		for child in shrine_root.get_children():
			var shrine := child as Node3D
			if shrine != null and absf(shrine.position.x - x) < 2.8:
				return true
	var arena_root := get_node_or_null("Arenas") as Node3D
	if arena_root != null:
		for child in arena_root.get_children():
			var marker := child as Node3D
			if marker != null and absf(marker.position.x - x) < 3.4:
				return true
	return false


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
		prop.kind = (index % 6) as InteractiveProp.Kind
		var region := zone_at((x0 + x1) * 0.5)
		match prop.kind:
			InteractiveProp.Kind.GRASS:
				prop.tint = [
					Color(0.24, 0.37, 0.27),
					Color(0.3, 0.43, 0.45),
					Color(0.43, 0.37, 0.23),
					Color(0.22, 0.39, 0.35)
				][region]
			InteractiveProp.Kind.FLOWER:
				# Faded, dusk-muted blooms keep the remains of life from reading
				# as cheerful garden dressing in the ruined corridor.
				prop.tint = [
					Color(0.43, 0.27, 0.37),
					Color(0.43, 0.52, 0.56),
					Color(0.57, 0.39, 0.23),
					Color(0.39, 0.34, 0.49)
				][region]
			InteractiveProp.Kind.RUBBLE:
				prop.tint = [
					Color(0.43, 0.48, 0.53),
					Color(0.48, 0.59, 0.68),
					Color(0.6, 0.43, 0.29),
					Color(0.35, 0.51, 0.5)
				][region]
			InteractiveProp.Kind.SHIELD:
				prop.tint = [
					Color(0.34, 0.24, 0.19),
					Color(0.27, 0.37, 0.42),
					Color(0.46, 0.31, 0.18),
					Color(0.25, 0.38, 0.34)
				][region]
			InteractiveProp.Kind.BONES:
				prop.tint = [
					Color(0.48, 0.44, 0.37),
					Color(0.48, 0.57, 0.61),
					Color(0.57, 0.44, 0.3),
					Color(0.4, 0.52, 0.48)
				][region]
			InteractiveProp.Kind.TORCH:
				prop.tint = [
					Color(0.38, 0.31, 0.24),
					Color(0.31, 0.39, 0.42),
					Color(0.52, 0.35, 0.2),
					Color(0.28, 0.42, 0.39)
				][region]
		# Repeatable per-platform variation: a little asymmetry without random
		# placements changing between runs or crowding the jump lane.
		var variation := fposmod((x0 + 7.0) * 0.173, 1.0)
		prop.scale = Vector3.ONE * (0.82 + variation * 0.32)
		prop.rotation.y = variation * TAU
		var prop_x := lerpf(x0 + 1.0, x1 - 1.0, 0.35 + variation * 0.3)
		# Preserve negative space around shrines and arena centres. Decoration
		# should frame a decision or fight, not occupy its visual landing zone.
		if _is_focal_space(prop_x):
			index += 1
			continue
		prop.position = Vector3(prop_x, float(span["top"]), 0.68)
		add_child(prop)
		# Broad platforms can carry a secondary scrap cluster. Keep it near the
		# far edge and small so the centre lane stays readable for combat.
		if x1 - x0 > 12.0 and index % 2 == 0:
			var scrap_x := lerpf(x0 + 1.1, x1 - 1.1, 0.83)
			if not _is_focal_space(scrap_x):
				var scrap := INTERACTIVE_PROP_SCRIPT.new() as InteractiveProp
				scrap.kind = InteractiveProp.Kind.RUBBLE
				scrap.tint = [
					Color(0.36, 0.4, 0.46),
					Color(0.38, 0.48, 0.53),
					Color(0.48, 0.36, 0.24),
					Color(0.3, 0.45, 0.42)
				][region]
				scrap.scale = Vector3.ONE * 0.56
				scrap.rotation.y = variation * TAU + 0.7
				scrap.position = Vector3(scrap_x, float(span["top"]), 0.22)
				add_child(scrap)
		index += 1


func _build_bridges() -> void:
	## Stone causeways join every authored platform into one continuous route.
	## Their deck follows each pair of platform heights, keeping the original
	## silhouettes while removing lethal gaps from the playable path.
	if _spans.size() < 2:
		return
	var sorted := _spans.duplicate()
	sorted.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return float(a["x0"]) < float(b["x0"])
	)
	var bridge_count := 0
	for i in range(sorted.size() - 1):
		var left: Dictionary = sorted[i]
		var right: Dictionary = sorted[i + 1]
		var x0 := float(left["x1"])
		var x1 := float(right["x0"])
		var gap := x1 - x0
		if gap < 0.12:
			continue
		var left_top := float(left["top"])
		var right_top := float(right["top"])
		var top := (left_top + right_top) * 0.5
		var slope := atan2(right_top - left_top, gap)
		var span := gap + 0.16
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
		stone.albedo_color = [
			Color(0.25, 0.32, 0.32),
			Color(0.28, 0.39, 0.46),
			Color(0.43, 0.34, 0.24),
			Color(0.24, 0.37, 0.34)
		][bridge_region]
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
		# Narrow recessed joints break the causeway into readable stone blocks.
		var joint_material := StandardMaterial3D.new()
		joint_material.albedo_color = Color(0.055, 0.075, 0.09, 1.0)
		joint_material.roughness = 1.0
		for joint_index in 2:
			var joint := MeshInstance3D.new()
			var joint_mesh := BoxMesh.new()
			joint_mesh.size = Vector3(0.018, 0.012, 0.58)
			joint.mesh = joint_mesh
			joint.material_override = joint_material
			joint.position = Vector3((float(joint_index) - 0.5) * span * 0.42, 0.006, 0.45)
			bridge.add_child(joint)
		bridge.position = Vector3((x0 + x1) * 0.5, top, 0.0)
		bridge.rotation.z = slope
		add_child(bridge)
		_spans.append({"x0": x0, "x1": x1, "top": top})
		bridge_count += 1


func _build_gap_water() -> void:
	## Shallow, dark water remains visible beneath the causeways as scenery.
	## All platform gaps are bridged; this water has no collision or damage.
	if _spans.size() < 2:
		return
	var sorted := _spans.duplicate()
	sorted.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return float(a["x0"]) < float(b["x0"])
	)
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
		water.name = "CausewayWater_%02d" % i
		var plane := PlaneMesh.new()
		plane.size = Vector2(x1 - x0, 3.6)
		water.mesh = plane
		water.material_override = material
		water.position = Vector3((x0 + x1) * 0.5, FALL_Y - 0.02, 0.0)
		add_child(water)


func _build_world_mechanics() -> void:
	## Each later world gets its own answerable terrain mechanic: slick frost,
	## timed kiln vents, warning thorns, or rising tide surges. Broken March keeps
	## its established pendulum hazards as the campaign's training ground.
	var world_index := floori(float(route_profile) / 5.0)
	if world_index <= 0:
		return
	var kind := world_index - 1
	var stage_index := route_profile % 5
	var extents_by_world: Array[Vector3] = [
		Vector3(2.8, 0.24, 1.25),
		Vector3(0.72, 0.9, 0.72),
		Vector3(1.55, 0.55, 1.0),
		Vector3(3.4, 0.72, 1.25),
	]
	for zone in 4:
		var x := 24.0 + float(zone) * 42.0 + float(stage_index - 2) * 1.15
		x = clampf(x, 8.0, PORTAL_X - 6.0)
		var hazard := REGIONAL_HAZARD_SCRIPT.new() as RegionalHazard
		hazard.name = "RegionalMechanic_%02d" % zone
		hazard.kind = kind
		hazard.half_extents = extents_by_world[kind]
		hazard.phase_offset = float(stage_index) * 0.41 + float(zone) * 0.63
		hazard.position = Vector3(x, ground_height_at(x), PLAY_Z)
		add_child(hazard)


func _build_arena_hazard() -> void:
	## Each authored point adds a readable dodge/brace decision to its arena.
	## The hazard has no blocking collision; every variant edits this list in the
	## Inspector and keeps the base route's checked jump geometry.
	for index in arena_hazard_positions.size():
		var point := arena_hazard_positions[index]
		var hazard := SWING_HAZARD_SCRIPT.new() as SwingHazard
		hazard.name = "SwingingReliquary_%02d" % index
		var hazard_zone := clampi(floori(point.x / 42.0), 0, 3)
		hazard.reliquary_tint = _region_color(hazard_zone, 0.12)
		hazard.position = Vector3(point.x, ground_height_at(point.x) + point.y, PLAY_Z)
		add_child(hazard)


func _build_jump_telegraphs() -> void:
	## Crosswise stone inlays mark gaps that demand full running pace, giving a
	## visual teach-before-test cue without adding collision or narrowing the lane.
	if _spans.size() < 2:
		return
	var sorted := _spans.duplicate()
	sorted.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return float(a["x0"]) < float(b["x0"])
	)
	for index in range(sorted.size() - 1):
		var left: Dictionary = sorted[index]
		var right: Dictionary = sorted[index + 1]
		var gap_start := float(left["x1"])
		var gap_end := float(right["x0"])
		var gap_width := gap_end - gap_start
		# The current route has one 1.8 m gap that requires running. Keep the cue
		# threshold explicit and quiet; wider gaps are rejected by check_level.py.
		if gap_width < 1.65 or gap_width > 2.45:
			continue
		var zone := zone_at(gap_start)
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = _region_color(zone, -0.05)
		var top := float(left["top"])
		for stripe_index in 4:
			var stripe := MeshInstance3D.new()
			stripe.name = "RunUpCue_%02d_%d" % [index, stripe_index]
			var mesh := BoxMesh.new()
			mesh.size = Vector3(0.1, 0.012, 0.62)
			stripe.mesh = mesh
			stripe.material_override = material
			stripe.position = Vector3(
				gap_start - 0.45 - float(stripe_index) * 0.24, top + 0.018, FLOOR_Z
			)
			stripe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(stripe)
		var landing := MeshInstance3D.new()
		landing.name = "LandingCue_%02d" % index
		var landing_mesh := BoxMesh.new()
		landing_mesh.size = Vector3(0.055, 0.012, 0.52)
		landing.mesh = landing_mesh
		landing.material_override = material
		landing.position = Vector3(gap_end + 0.16, float(right["top"]) + 0.018, FLOOR_Z)
		landing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(landing)


func _load_route_layout() -> void:
	route_platforms.clear()
	if route_layout_json.strip_edges().is_empty():
		return
	var parsed: Variant = JSON.parse_string(route_layout_json)
	if not parsed is Array:
		push_error("Level route_layout_json must be an array of [x, top_y, width] platforms")
		return
	for entry in parsed as Array:
		if not entry is Array or (entry as Array).size() != 3:
			push_error("Level route layout entries must contain exactly three numbers")
			route_platforms.clear()
			return
		var values := entry as Array
		route_platforms.append(Vector3(float(values[0]), float(values[1]), float(values[2])))


func _apply_route_profile() -> void:
	## Each campaign scene carries its own explicit platform route. Keep rails,
	## dressing, landmarks, and pickups in the shared authored scene; replace only
	## the walkable floor blocks, then move floor-attached objects by the terrain
	## height delta at their X coordinate.
	if route_platforms.is_empty():
		return
	var floors := get_node_or_null("Floors") as Node3D
	if floors == null:
		return
	var original: Array[Dictionary] = []
	var blocks: Array[Block] = []
	for child in floors.get_children():
		var block := child as Block
		if block == null:
			continue
		if block.visible_block:
			blocks.append(block)
			var half_width := block.size.x * 0.5
			(
				original
				. append(
					{
						"x0": block.position.x - half_width,
						"x1": block.position.x + half_width,
						"top": block.position.y + block.size.y * 0.5,
					}
				)
			)
	blocks.sort_custom(func(a: Block, b: Block) -> bool: return a.position.x < b.position.x)
	for index in route_platforms.size():
		var layout := route_platforms[index]
		var block: Block
		if index < blocks.size():
			block = blocks[index]
		else:
			block = BlockScene.instantiate() as Block
			floors.add_child(block)
		block.name = "RouteFloor%02d" % index
		var width := maxf(1.0, layout.z)
		block.size = Vector3(width, SLAB_DEPTH, 1.2)
		block.position = Vector3(layout.x, layout.y - SLAB_DEPTH * 0.5, FLOOR_Z)
		block.visible_block = true
		block.tint = _region_color(zone_at(layout.x), -0.12)
	for index in range(route_platforms.size(), blocks.size()):
		var unused := blocks[index]
		floors.remove_child(unused)
		unused.queue_free()
	var revised: Array[Dictionary] = []
	for block in floors.get_children():
		var floor_block := block as Block
		if floor_block == null or not floor_block.visible_block:
			continue
		var half_width := floor_block.size.x * 0.5
		(
			revised
			. append(
				{
					"x0": floor_block.position.x - half_width,
					"x1": floor_block.position.x + half_width,
					"top": floor_block.position.y + floor_block.size.y * 0.5,
				}
			)
		)
	for attached_group in [
		"SoulSpots",
		"HeartSpots",
		"Checkpoints",
		"Shrines",
		"StoryNPCs",
		"Landmarks",
		"Decor",
	]:
		for attached in _markers_under(attached_group):
			var old_top := _height_on_route(original, attached.position.x)
			var new_top := _height_on_route(revised, attached.position.x)
			if is_finite(old_top) and is_finite(new_top):
				attached.position.y += new_top - old_top


func _height_on_route(spans: Array[Dictionary], x: float) -> float:
	## Query exact floor first; in a bridge gap interpolate between adjacent deck
	## edges so pickups and actors stay seated on the causeway.
	var floor_height := -INF
	for span in spans:
		if x >= float(span["x0"]) and x <= float(span["x1"]):
			floor_height = maxf(floor_height, float(span["top"]))
	if floor_height > -INF:
		return floor_height
	var left_edge := -INF
	var left_top := 0.0
	var right_edge := INF
	var right_top := 0.0
	for span in spans:
		var x0 := float(span["x0"])
		var x1 := float(span["x1"])
		if x1 < x and x1 > left_edge:
			left_edge = x1
			left_top = float(span["top"])
		if x0 > x and x0 < right_edge:
			right_edge = x0
			right_top = float(span["top"])
	if left_edge == -INF:
		return right_top if right_edge < INF else 0.0
	if right_edge == INF:
		return left_top
	var ratio := (x - left_edge) / maxf(0.001, right_edge - left_edge)
	return lerpf(left_top, right_top, ratio)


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
		(
			_spans
			. append(
				{
					"x0": origin.x - box.size.x * 0.5,
					"x1": origin.x + box.size.x * 0.5,
					"top": origin.y + box.size.y * 0.5,
				}
			)
		)


func _prune_floating_debris() -> void:
	## Remove high, detached placeholder slabs that read as floating cubes in the
	## final-gate view. Grounded fragments remain; these have no gameplay role.
	var decor := get_node_or_null("Decor") as Node3D
	if decor == null:
		return
	for child in decor.get_children():
		var shard := child as MeshInstance3D
		if shard == null or not shard.name.begins_with("Shard"):
			continue
		var shard_mesh := shard.mesh as BoxMesh
		if shard_mesh == null:
			continue
		var ground := ground_height_at(shard.position.x)
		var bottom := shard.position.y - shard_mesh.size.y * 0.5
		if bottom > ground + 0.45:
			shard.visible = false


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


func mechanic_tip() -> String:
	match floori(float(route_profile) / 5.0):
		1:
			return "Frost path: ice reduces traction—counter-steer early."
		2:
			return "Ember vents flare after their warning glow. Cross between bursts."
		3:
			return "Thorns retract after their warning pulse. Dash through the safe window."
		4:
			return "Tide surges are brief. Watch the glow and cross when the current falls."
	return ""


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
