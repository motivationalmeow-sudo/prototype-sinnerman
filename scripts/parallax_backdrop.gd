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


func _ready() -> void:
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
