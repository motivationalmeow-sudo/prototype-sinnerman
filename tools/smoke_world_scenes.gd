extends SceneTree
## Load every numbered stage scene and verify its editable world landmark tree.
## This catches broken PackedScene/resource links that text-only validation cannot.

const LEVEL_COUNT := 25
const LANDMARK_COUNT := 4


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var failures: PackedStringArray = []
	for level_number in range(1, LEVEL_COUNT + 1):
		var path := "res://scenes/levels/level%02d.tscn" % level_number
		var packed := load(path) as PackedScene
		if packed == null:
			failures.append("cannot load %s" % path)
			continue
		var level := packed.instantiate()
		if level == null:
			failures.append("cannot instantiate %s" % path)
			continue
		var expected_root := "Level%02d" % level_number
		if level.name != expected_root:
			failures.append("%s has root node %s" % [path, level.name])
		var features := level.get_node_or_null("WorldFeatures") as Node3D
		if features == null:
			failures.append("%s has no WorldFeatures node" % path)
		else:
			var landmarks := features.get_children()
			if landmarks.size() != LANDMARK_COUNT:
				failures.append("%s has %d landmarks, expected %d" % [path, landmarks.size(), LANDMARK_COUNT])
			for landmark in landmarks:
				if landmark.get_child_count() < 3:
					failures.append("%s/%s has too few visual nodes" % [path, landmark.name])
		level.free()
	if not failures.is_empty():
		for failure in failures:
			printerr("smoke_world_scenes: FAIL " + failure)
		quit(1)
		return
	print("smoke_world_scenes: DONE 25 stage scenes loaded with four editable landmarks each")
	quit(0)
