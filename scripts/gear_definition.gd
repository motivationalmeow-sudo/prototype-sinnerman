class_name GearDefinition
extends Resource
## Persistent, auto-equipped campaign loot. Power is compared only within a slot.

@export var id: StringName = &"unnamed_gear"
@export var display_name: String = "Unnamed Relic"
@export_enum("Weapon", "Armor", "Boots") var slot: int = 0
@export_range(1, 10, 1) var power: int = 1
@export_range(0, 4, 1) var attack_bonus: int = 0
@export_range(0, 6, 1) var health_bonus: int = 0
@export_range(0, 3, 1) var dash_bonus: int = 0
@export_enum("Common", "Rare", "Legendary") var rarity: int = 0
@export_range(0.0, 2.0, 0.05) var slow_duration: float = 0.0
@export_range(0.1, 1.0, 0.05) var slow_factor: float = 1.0
@export_range(0.0, 0.5, 0.05) var dash_recharge_bonus: float = 0.0
@export var accent: Color = Color(0.82, 0.7, 0.42, 1.0)


func slot_name() -> StringName:
	return [&"weapon", &"armor", &"boots"][slot]


func bonus_summary() -> String:
	var parts: PackedStringArray = []
	if attack_bonus > 0:
		parts.append("+%d sword damage" % attack_bonus)
	if health_bonus > 0:
		parts.append("+%d maximum hearts" % health_bonus)
	if dash_bonus > 0:
		parts.append("+%d dash charge" % dash_bonus)
	if slow_duration > 0.0 and slow_factor < 1.0:
		var slow_percent := roundi((1.0 - slow_factor) * 100.0)
		parts.append("slows hounds %d%% for %.1fs" % [slow_percent, slow_duration])
	if dash_recharge_bonus > 0.0:
		parts.append("%.0f%% faster dash recovery" % (dash_recharge_bonus * 100.0))
	return ", ".join(parts)
