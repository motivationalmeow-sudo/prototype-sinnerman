extends Node3D
## Give the panoramic plates different travel rates from the camera.

@export var camera_rig_path: NodePath = NodePath("../CameraRig")
@export var far_rate: float = 0.14
@export var mid_rate: float = 0.42
@export var chasm_rate: float = 0.72

var _camera_rig: Node3D
var _start_camera_x := 0.0
var _far_start := 0.0
var _mid_start := 0.0
var _chasm_start := 0.0

## Keep the far skyline as a few readable ruin masses, not a picket fence.
## The closer authored landmarks provide the zone-specific detail.
@export var show_distant_ruins: bool = true


func _ready() -> void:
	if show_distant_ruins:
		_build_distant_skyline()
	_camera_rig = get_node_or_null(camera_rig_path) as Node3D
	var far := get_node_or_null("Far") as Node3D
	var mid := get_node_or_null("Mid") as Node3D
	var chasm := get_node_or_null("Chasm") as Node3D
	if _camera_rig != null:
		_start_camera_x = _camera_rig.global_position.x
	if far != null:
		_far_start = far.position.x
	if mid != null:
		_mid_start = mid.position.x
	if chasm != null:
		_chasm_start = chasm.position.x


func _build_distant_skyline() -> void:
	## Layer a quiet ruin-city silhouette over the sky plate. Unshaded materials
	## keep the towers legible without lighting up the playfield.
	var skyline := Node3D.new()
	skyline.name = "DistantRuins"
	skyline.position = Vector3(0.0, 0.0, -36.0)
	add_child(skyline)
	var stone := StandardMaterial3D.new()
	stone.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	stone.albedo_color = Color(0.028, 0.032, 0.046)
	stone.roughness = 1.0
	var edge := StandardMaterial3D.new()
	edge.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	edge.albedo_color = Color(0.026, 0.045, 0.075)
	edge.emission_enabled = true
	edge.emission = Color(0.006, 0.016, 0.04)
	edge.emission_energy_multiplier = 0.45
	var window_mat := StandardMaterial3D.new()
	window_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	window_mat.albedo_color = Color(0.12, 0.25, 0.42)
	window_mat.emission_enabled = true
	window_mat.emission = Color(0.018, 0.055, 0.13)
	window_mat.emission_energy_multiplier = 0.65
	var towers: Array[float] = [8.0, 29.0, 53.0, 77.0, 101.0, 125.0, 151.0]
	var region_tints: Array[Color] = [
		Color(0.68, 0.78, 1.0), Color(0.58, 0.86, 1.0),
		Color(1.0, 0.72, 0.48), Color(0.52, 0.92, 0.84),
	]
	for index in towers.size():
		var x: float = towers[index]
		var zone := mini(3, floori(x / 42.0))
		var local_stone := stone.duplicate() as StandardMaterial3D
		local_stone.albedo_color = stone.albedo_color * region_tints[zone]
		var local_edge := edge.duplicate() as StandardMaterial3D
		local_edge.albedo_color = edge.albedo_color * region_tints[zone]
		local_edge.emission = edge.emission * region_tints[zone]
		var local_window := window_mat.duplicate() as StandardMaterial3D
		local_window.albedo_color = window_mat.albedo_color * region_tints[zone]
		local_window.emission = window_mat.emission * region_tints[zone]
		var height := 3.2 + float((index * 7) % 6) * 0.62
		var width := 1.8 + float(index % 3) * 0.55
		_add_skyline_box(skyline, local_stone, Vector3(x, 5.5 + height * 0.5, 0.0), Vector3(width, height, 1.0))
		# Broken shoulders and narrow edge caps turn the plain silhouette into ruins.
		if index % 2 == 0:
			_add_skyline_box(skyline, local_stone, Vector3(x - width * 0.37, 5.5 + height + 0.48, 0.0), Vector3(width * 0.28, 0.95, 1.0))
		_add_skyline_box(skyline, local_edge, Vector3(x, 5.5 + height, 0.52), Vector3(width * 0.92, 0.07, 0.035))
		if index % 3 == 1:
			_add_skyline_box(skyline, local_window, Vector3(x + width * 0.12, 6.45 + height * 0.34, 0.56), Vector3(0.11, 0.28, 0.025))
		# A lower broken wall connects some towers into a distant fortress line.
		if index < towers.size() - 1 and index % 2 == 0:
			var next_x: float = towers[index + 1]
			var span := next_x - x
			_add_skyline_box(skyline, local_stone, Vector3((x + next_x) * 0.5, 6.05, 0.0), Vector3(span * 0.72, 1.1, 0.8))


func _add_skyline_box(parent: Node3D, material: Material, at: Vector3, dimensions: Vector3) -> void:
	var piece := MeshInstance3D.new()
	var block := BoxMesh.new()
	block.size = dimensions
	piece.mesh = block
	piece.material_override = material
	piece.position = at
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(piece)


func _process(_delta: float) -> void:
	if _camera_rig == null or not is_instance_valid(_camera_rig):
		return
	var travel := _camera_rig.global_position.x - _start_camera_x
	var far := get_node_or_null("Far") as Node3D
	var mid := get_node_or_null("Mid") as Node3D
	var chasm := get_node_or_null("Chasm") as Node3D
	if far != null:
		far.position.x = _far_start + travel * far_rate
	if mid != null:
		mid.position.x = _mid_start + travel * mid_rate
	if chasm != null:
		chasm.position.x = _chasm_start + travel * chasm_rate
