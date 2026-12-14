class_name ManaComponent
extends Node

## Current/max mana (MP). Spent by skills such as Sword Dash, restored by
## parries, perfect dodges, and passive/timed regeneration.

signal changed(current: float, maximum: float)

@export var max_mana: float = 50.0
@export var regen_per_second: float = 2.0
@export var start_full: bool = true

var current_mana: float = 0.0
var _regen_effects: Array[Vector2] = []


func _ready() -> void:
	current_mana = max_mana if start_full else 0.0


func _physics_process(delta: float) -> void:
	var rate := regen_per_second
	for i in range(_regen_effects.size() - 1, -1, -1):
		var effect := _regen_effects[i]
		rate += effect.x
		effect.y -= delta
		if effect.y <= 0.0:
			_regen_effects.remove_at(i)
		else:
			_regen_effects[i] = effect
	if rate > 0.0 and current_mana < max_mana:
		restore(rate * delta)


func has(amount: float) -> bool:
	return current_mana >= amount


func spend(amount: float) -> bool:
	if amount <= 0.0:
		return true
	if current_mana < amount:
		return false
	current_mana -= amount
	changed.emit(current_mana, max_mana)
	return true


func restore(amount: float) -> void:
	if amount <= 0.0 or current_mana >= max_mana:
		return
	current_mana = minf(current_mana + amount, max_mana)
	changed.emit(current_mana, max_mana)


func add_regen(per_second: float, duration: float) -> void:
	if per_second > 0.0 and duration > 0.0:
		_regen_effects.append(Vector2(per_second, duration))


func is_regenerating() -> bool:
	return not _regen_effects.is_empty()


func reset() -> void:
	_regen_effects.clear()
	current_mana = max_mana
	changed.emit(current_mana, max_mana)
