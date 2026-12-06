class_name KeyBindings
extends RefCounted
## Reading the keyboard when the InputMap may not exist.
##
## This is its own file because it is a self-contained concern - "is this key
## held, given that actions are registered at runtime" - and because player.gd
## is at the size where another private helper has to earn its line.
##
## The pattern it replaces caused two real bugs, both recorded here so they are
## not reintroduced:
##
##   * **Doubling.** The old helper checked the InputMap AND the physical key, so
##     a key bound to an action was counted twice and the character moved at
##     double speed on that axis.
##   * **Firing every frame.** A held physical key with no action behind it has
##     no "just pressed" edge, so the caller tracks what it saw last frame and
##     this subtracts it. That state is the caller's (the player's verb table),
##     which is why it is passed in rather than owned here.


static func just_pressed(
		action: String, fallback_key: Key, previously_held: Dictionary) -> bool:
	## True on the frame `action` starts, whether the InputMap provides it or we
	## are falling back to the physical key.
	if InputMap.has_action(action):
		return Input.is_action_just_pressed(action)
	if fallback_key == KEY_NONE:
		return false
	# The fallback is a raw key, which has no edge of its own: compare against
	# what the caller saw last frame. Without this the verb would fire on every
	# frame the key was down.
	var was_held: bool = previously_held.get(action, false)
	return Input.is_physical_key_pressed(fallback_key) and not was_held


static func pressed(action: String, keys: Array) -> bool:
	## True while held. ONE source answers: an action that exists is asked once,
	## and only if it does not exist are the physical keys consulted.
	if InputMap.has_action(action):
		return Input.is_action_pressed(action)
	for key in keys:
		if Input.is_physical_key_pressed(key as Key):
			return true
	# Modifier keys are not in `keycode`, they are in `keycode & KEY_MASK_MOD`,
	# so a physical-key test for KEY_CTRL is never true and the fallback would
	# be a dead path (-1 means "held" here, see the caller). Only reached when
	# the action map is missing entirely, which is the standalone-F6 case this
	# whole helper exists for.
	if Input.is_physical_key_pressed(KEY_CTRL):
		return true
	return false


static func horizontal() -> Vector2:
	## Horizontal input, -1..1. ONLY the X axis.
	##
	## This is a side-scroller: Y is owned by gravity. Reading a Y direction here
	## and then ignoring it cost one real bug - the direction was normalised,
	## which SLOWED diagonal movement. Jumping while running gave
	## `normalize(1, -1).x = 0.707`, so he lost 29% of his speed in the air while
	## A+W on the ground still ran at full speed. Normalising a 1-D value is
	## always wrong, so there is nothing left to normalise.
	# `get_action_strength`, not is_action_pressed: a stick or a trigger has a
	# range, and flattening it to 0 or 1 means there is no such thing as walking
	# slowly. On a keyboard the strength is still exactly 0 or 1, so the
	# digital behaviour is unchanged.
	var dir := Vector2.ZERO
	if InputMap.has_action("move_left"):
		dir.x -= Input.get_action_strength("move_left")
	elif Input.is_physical_key_pressed(KEY_A) \
			or Input.is_physical_key_pressed(KEY_LEFT):
		dir.x -= 1.0
	if InputMap.has_action("move_right"):
		dir.x += Input.get_action_strength("move_right")
	elif Input.is_physical_key_pressed(KEY_D) \
			or Input.is_physical_key_pressed(KEY_RIGHT):
		dir.x += 1.0
	return dir.clamp(Vector2(-1.0, 0.0), Vector2(1.0, 0.0))


static func remember_held(verbs: Dictionary, seen: Dictionary) -> void:
	## Keep the caller's "already seen this key down" table up to date. The table
	## is the caller's because it is per-frame state that must NOT be shared
	## between two players or two scenes.
	for action: String in verbs:
		if held_now(action, (verbs[action] as Key)):
			seen[action] = true
		else:
			seen.erase(action)


static func held_now(action: String, fallback_key: Key) -> bool:
	## What the caller should remember for the next just_pressed() call.
	if InputMap.has_action(action):
		return false
	return Input.is_physical_key_pressed(fallback_key)
