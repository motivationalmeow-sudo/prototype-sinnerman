class_name BlockReporter
extends RefCounted
## Says what stopped him, on screen, when he stalls.
##
## Two rounds of "I can't move further" were answered by reading the level data
## and guessing, and both guesses were wrong. The engine already knows the
## answer - the collider's name - and the player can see the screen, so the
## cheapest fix is to stop guessing and print it where it happens.
##
## This lives outside player.gd because player.gd is at its line cap and this is
## the one self-contained block in it: it holds its own two pieces of state, it
## reads nothing but the body it is handed, and the answer goes out through a
## signal. Nothing in the physics path depends on it, so it is also the safest
## thing to lift out of a file nobody may safely rewrite.
##
## Call it AFTER move_and_slide(), which is the only moment
## get_slide_collision_count() has anything to say.

## The body's own corridor bounds, handed in rather than restated. A second copy
## of a number that the level owns is how the player ended up pinned at x=57.5.
var min_x: float = 0.0
var max_x: float = 0.0
## Wants a report at all. False silences the comparison bookkeeping.
var enabled: bool = true

## Rate limit, so a wall does not print sixty times a second.
var _cooldown: float = 0.0
## One report per distinct blocker, so the log stays readable.
var _seen: Dictionary = {}


static func for_bounds(bounds_min: float, bounds_max: float) -> BlockReporter:
	## A factory rather than `_init(...)`: the virtual takes no arguments, so an
	## overloaded `_init` does not match its parent and the script will not
	## compile. check_scope.py caught exactly that.
	var reporter := BlockReporter.new()
	reporter.min_x = bounds_min
	reporter.max_x = bounds_max
	return reporter


func tick(delta: float, body: CharacterBody3D) -> Dictionary:
	## Look once per physics frame. Returns {} when there is nothing to say, or
	## {"what": String, "at": Vector3} for the caller to announce.
	##
	## Returning the finding rather than emitting the body's signal is not
	## ceremony: `blocked` is declared on Player, and a class that declares a
	## signal is the class that emits it. Reaching into another object's signal
	## to `.emit()` it also makes the signal look dead to check_api.py, which is
	## correct - one owner is the whole rule.
	if not enabled or body == null:
		return {}
	if _cooldown > 0.0:
		_cooldown -= delta
		return {}
	# Only when he is trying to move and is not moving.
	if absf(body.velocity.x) < 0.5:
		return {}
	for i in body.get_slide_collision_count():
		# NOT `hit`: that is a signal on the Player class, and a local of the
		# same name shadows it - SHADOWED_VARIABLE, on every reload.
		var touch := body.get_slide_collision(i)
		var collided := touch.get_collider() as Node3D
		if collided == null or collided == body:
			continue
		var key: String = collided.name
		if _seen.get(key, false):
			continue
		_seen[key] = true
		_cooldown = 1.5
		var layer: int = -1
		if collided is CollisionObject3D:
			layer = (collided as CollisionObject3D).collision_layer
		print("[blocked] %s at x=%.2f y=%.2f  (layers %d)" % [
			key, collided.global_position.x, collided.global_position.y, layer])
		return {"what": key, "at": collided.global_position}
	# Nothing touched him and he still could not move: the boundary clamp did
	# it. That is worth saying out loud, because it is exactly the failure mode
	# that produced two rounds of "I cannot move further" with an empty blocker
	# report - a wall made of arithmetic, not geometry.
	var clamped: bool = body.global_position.x >= max_x - 0.02 \
		or body.global_position.x <= min_x + 0.02
	if clamped and not _seen.get("corridor", false):
		_seen["corridor"] = true
		_cooldown = 1.5
		print("[blocked] the corridor clamp at x=%.2f (player.gd)" % [
			body.global_position.x])
		return {"what": "corridor bound", "at": body.global_position}
	return {}


func reset() -> void:
	## A new run is a new set of walls: the first one he meets must be reported
	## again rather than swallowed by the previous run's memory.
	_cooldown = 0.0
	_seen.clear()
