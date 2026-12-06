class_name Lord
extends Enemy
## THE LORD: what is behind the gate.
##
## The hound is the game's grammar - a telegraph, a lunge, a punish window - and
## the Lord is that grammar spoken in a longer sentence. He is not a new set of
## verbs to learn in the last thirty seconds of a run; he is the same three
## moves, slower, wider, and with a tell you have been reading since screen one.
##
## WHY HE EXISTS. The gate used to open onto a win panel: four rooms of fighting
## followed by walking into a door. A roguelike run that ends in a door is the
## one thing a vertical slice cannot get away with, because the loop it just
## taught ("read the tell, punish the recovery") is never asked for a second
## time. So the gate opens and he is standing in it.
##
## WHY HE INHERITS THE HOUND. Gravity, the collider, the hit reaction, the death
## tween and the smoke are all correct already. A boss with its own physics is a
## second implementation of the same thing, and the two would drift.
##
## THREE PHASES, ONE TELL. He gains speed and reach, never a new surprise:
##
##   3 hunts    - approach, telegraph, bite. Learn his rhythm.
##   2 hunts    - the same, but he breaks into a charge at range. Longer travel,
##                same windup, so it punishes standing still rather than reading.
##   1 hunt     - he calls two hounds. The screen gets crowded at exactly the
##                moment you have learned to trust your spacing.
##
## The phases are HP, not a timer: damage is what moves him, so a player who
## runs away forever sees phase one forever and gains nothing. That is the
## difference between a boss and a wall.

## Fired once when he dies. main.gd opens the gate on it.
signal defeated

## Fired when phase three calls its hounds, so the world can shake.
signal summoned

## Total health. Fourteen swings is roughly thirty-five seconds of committed
## fighting at the pace the four rooms taught, which is long enough to matter
## and short enough that a run does not become a siege.
const MAX_HP: int = 14

## The phase boundaries, as fractions of MAX_HP still standing. Descending, so
## the first entry is the hardest.
const PHASE_CUTS: Array[float] = [0.34, 0.67]

## x range he may be summoned in, relative to the gate. He must not spawn inside
## the player, the wall, or the portal he is guarding.
const SPAWN_OFFSET_X: float = -7.0

const HOUND_SCENE = preload("res://scenes/enemy.tscn")

var _phase: int = 3
var _swings_taken: int = 0
var _charge_left: float = 0.0
var _charge_dir: float = 1.0
var _summoned: bool = false

@onready var _shape: CollisionShape3D = $CollisionShape3D


func health_fraction() -> float:
	## 1.0 to 0.0. The bar reads this rather than keeping its own copy, so a
	## phase break and the bar can never disagree.
	return clampf(float(_hp) / float(MAX_HP), 0.0, 1.0)


func _ready() -> void:
	# Deliberately NOT calling super(): Enemy._ready() randomises speed by +-15%
	# and sets `_hp = max_hp`, and a boss whose damage threshold wobbles run to
	# run makes the phase breaks feel arbitrary. Everything else it does is
	# repeated here with fixed values, so there is one source of truth per field.
	add_to_group("enemies")
	max_hp = MAX_HP
	_hp = MAX_HP
	base_speed = 2.35
	_speed = base_speed
	# Bigger tell than a hound: the player has to be able to see it across the
	# arena, and he is more than twice a hound's size.
	windup_time = 0.62
	catch_distance = 1.9
	lunge_range = 3.6
	bite_cooldown = 1.5
	if sprite != null:
		sprite.flip_h = true
		sprite.modulate = Color(0.72, 0.62, 1.0, 1.0)
	if eyes != null:
		eyes.light_color = Color(0.72, 0.55, 1.0)
		eyes.light_energy = 2.4
	_set_phase(3)


func _set_phase(phase: int) -> void:
	if phase == _phase and _swings_taken > 0:
		return
	_phase = phase
	bite_cooldown = [1.5, 1.15, 0.9][3 - phase]
	windup_time = [0.62, 0.52, 0.44][3 - phase]
	# The body grows a little with each phase. It is the cheapest possible tell
	# that the fight changed, and it is honest: he really is closer to you.
	var bulk: float = [1.0, 1.12, 1.26][3 - phase]
	if sprite != null:
		sprite.pixel_size = 0.0206 * bulk
		sprite.modulate = [
			Color(0.72, 0.62, 1.0, 1.0),
			Color(0.86, 0.5, 0.86, 1.0),
			Color(1.0, 0.42, 0.44, 1.0),
		][3 - phase]
	if eyes != null:
		eyes.light_color = sprite.modulate if sprite != null else Color.WHITE
		eyes.light_energy = 2.4 + float(3 - phase) * 0.9


func hurt(damage: int, from_x: float, _knockback: float,
		stun_seconds: float = -1.0) -> bool:
	## He takes damage like a hound but is not knocked back: a boss that slides
	## across the room is a boss whose telegraphs are cancelled by mashing. The
	## hit still cancels his windup, so interrupting him is the reward.
	var killed: bool = super.hurt(damage, from_x, 0.0, stun_seconds)
	if killed:
		defeated.emit()
		return true
	_swings_taken += 1
	var remaining: float = float(_hp) / float(MAX_HP)
	var wanted: int = 3
	if remaining <= PHASE_CUTS[0]:
		wanted = 1
	elif remaining <= PHASE_CUTS[1]:
		wanted = 2
	if wanted != _phase:
		_set_phase(wanted)
	return false


func _physics_process(delta: float) -> void:
	## Enemy has no _process; he drives himself from _physics_process, so this is
	## the only place a boss behaviour may hook in. Charge and summon are ticked
	## here, BEFORE super(), so the movement the parent integrates this frame is
	## the movement this frame decided on.
	_tick_charge(delta)
	_tick_summon()
	super._physics_process(delta)


func _tick_charge(delta: float) -> void:
	## Phase two and one: a long traverse at range, with the SAME windup in front
	## of the bite. It punishes standing still, not reading - which keeps the
	## fight about a skill the player already has.
	if _charge_left > 0.0:
		_charge_left -= delta
		velocity.x = _charge_dir * 7.5
		if _charge_left <= 0.0:
			velocity.x *= 0.3
			# Drop the flare with the commit. Left on, he glows at charge strength
			# for the rest of the run and the next tell has nothing to say.
			_restore_eye_energy()
		return
	if _phase > 2 or _windup_left > 0.0 or _bite_cooldown_left > 0.0:
		return
	if target == null or not is_instance_valid(target) or not is_on_floor():
		return
	var dist: float = global_position.distance_to(target.global_position)
	if dist <= lunge_range or dist >= 14.0:
		return
	_charge_left = 0.55
	_charge_dir = signf((target.global_position - global_position).x)
	if absf(_charge_dir) < 0.01:
		_charge_dir = 1.0
	# A charge he can be seen committing to: eyes flare and the body leans.
	if eyes != null:
		eyes.light_energy = 4.2


func _restore_eye_energy() -> void:
	if eyes != null:
		eyes.light_energy = 2.4 + float(3 - _phase) * 0.9


func _tick_summon() -> void:
	## Phase three's summons: two hounds, ONCE. He does not loop it, because a
	## boss that spawns without limit turns the fight into a race against the
	## spawner rather than against him.
	if _phase != 1 or _summoned or _hp > int(MAX_HP * PHASE_CUTS[0]):
		return
	_summoned = true
	_summon()


func _summon() -> void:
	for side in [-1.0, 1.0]:
		var hound := HOUND_SCENE.instantiate() as Enemy
		if hound == null:
			continue
		hound.position = global_position + Vector3(side * 2.6, 0.0, 0.0)
		hound.target = target
		get_parent().add_child(hound)
	summoned.emit()
