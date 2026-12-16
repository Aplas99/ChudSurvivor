class_name ExperienceComponent
extends Node

## Tracks player XP, level progression, and XP gain multiplier.
## Emits `leveled_up` once per level gained (including multi-level overflow).

signal xp_changed(current_xp: float, xp_to_next: float, level: int)
signal leveled_up(new_level: int)

@export var starting_level: int = 1
@export var base_xp_to_level: float = 200.0
@export var xp_linear_step: float = 85.0
@export var xp_quadratic_step: float = 20.0

var level: int = 1
var current_xp: float = 0.0
var xp_to_next: float = 200.0
var xp_gain_multiplier: float = 1.0


func _ready() -> void:
	level = maxi(starting_level, 1)
	xp_to_next = _xp_required_for_level(level)
	xp_changed.emit(current_xp, xp_to_next, level)


func add_xp(raw_amount: float) -> void:
	if raw_amount <= 0.0:
		return
	var gained := raw_amount * maxf(xp_gain_multiplier, 0.0)
	if gained <= 0.0:
		return

	current_xp += gained
	while current_xp >= xp_to_next:
		current_xp -= xp_to_next
		level += 1
		xp_to_next = _xp_required_for_level(level)
		leveled_up.emit(level)

	xp_changed.emit(current_xp, xp_to_next, level)


func get_progress_ratio() -> float:
	if xp_to_next <= 0.0:
		return 0.0
	return clampf(current_xp / xp_to_next, 0.0, 1.0)


func reset() -> void:
	level = maxi(starting_level, 1)
	current_xp = 0.0
	xp_to_next = _xp_required_for_level(level)
	xp_changed.emit(current_xp, xp_to_next, level)


func export_state() -> Dictionary:
	return {
		"level": level,
		"current_xp": current_xp,
		"xp_to_next": xp_to_next,
		"xp_gain_multiplier": xp_gain_multiplier,
	}


func import_state(state: Dictionary) -> void:
	level = maxi(int(state.get("level", starting_level)), 1)
	xp_to_next = float(state.get("xp_to_next", _xp_required_for_level(level)))
	current_xp = clampf(float(state.get("current_xp", 0.0)), 0.0, maxf(xp_to_next - 0.01, 0.0))
	xp_gain_multiplier = float(state.get("xp_gain_multiplier", 1.0))
	xp_changed.emit(current_xp, xp_to_next, level)


func get_xp_required_for_level(lvl: int) -> float:
	var n := float(maxi(lvl - 1, 0))
	return roundf(base_xp_to_level + xp_linear_step * n + xp_quadratic_step * n * n)


func _xp_required_for_level(lvl: int) -> float:
	return get_xp_required_for_level(lvl)
