class_name TimeScaleComponent
extends Node

## Per-actor time scale, so one actor can freeze in hit stop while the rest of
## the world keeps moving. The actor multiplies its physics delta, its
## animation speed and its movement by `scale` (move with move_body()).
## Global slow motion (Engine.time_scale) still applies on top of it.

signal scale_changed(scale: float)

var scale: float = 1.0
var world_scale: float = 1.0
var _hit_stop_scale: float = 1.0
var _hit_stop_left: float = 0.0


func hit_stop(duration: float, held_scale: float) -> void:
	if duration <= 0.0:
		return
	_hit_stop_left = maxf(_hit_stop_left, duration)
	_hit_stop_scale = held_scale
	_recompute_scale()


func set_world_scale(new_world_scale: float) -> void:
	world_scale = maxf(new_world_scale, 0.01)
	_recompute_scale()


func is_in_hit_stop() -> bool:
	return _hit_stop_left > 0.0


func move_body(body: CharacterBody3D) -> void:
	if scale <= 0.0:
		return
	if is_equal_approx(scale, 1.0):
		body.move_and_slide()
		return
	body.velocity *= scale
	body.move_and_slide()
	body.velocity /= scale


func _physics_process(_delta: float) -> void:
	if _hit_stop_left <= 0.0:
		return
	_hit_stop_left -= 1.0 / Engine.physics_ticks_per_second
	if _hit_stop_left <= 0.0:
		_hit_stop_left = 0.0
		_hit_stop_scale = 1.0
		_recompute_scale()


func _recompute_scale() -> void:
	var target := _hit_stop_scale if _hit_stop_left > 0.0 else world_scale
	_set_scale(target)


func _set_scale(value: float) -> void:
	if is_equal_approx(scale, value):
		return
	scale = value
	scale_changed.emit(scale)


static func find(actor: Node) -> TimeScaleComponent:
	if actor == null:
		return null
	for child in actor.get_children():
		if child is TimeScaleComponent:
			return child
	return null


static func ensure(actor: Node) -> TimeScaleComponent:
	var time := find(actor)
	if time == null:
		time = TimeScaleComponent.new()
		time.name = &"TimeScale"
		actor.add_child(time)
	return time
