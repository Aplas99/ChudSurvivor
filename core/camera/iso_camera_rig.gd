extends Node3D
class_name IsoCameraRig
## Third-person follow camera rig (Megabonk-style close perspective view)
## with smooth target tracking, free mouse look (captured cursor), scroll zoom,
## Q-E orbit, and real-time trauma-based screen shake.

@export var follow_target: Node3D:
	set(value):
		follow_target = value
		if is_inside_tree() and mouse_look_enabled and follow_target != null and not get_tree().paused:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
@export var follow_height: float = 1.25
@export var follow_smoothing: float = 10.0

@export_group("Zoom & Orbit")
@export var mouse_look_enabled: bool = true
@export var mouse_sensitivity: float = 0.0035
@export var invert_y: bool = false
@export var default_distance: float = 5.4
@export var min_distance: float = 3.2
@export var max_distance: float = 12.0
@export var zoom_step: float = 0.7
@export var zoom_smoothing: float = 10.0
@export var orbit_sensitivity: float = 0.005
@export var key_orbit_speed: float = 2.0
@export var min_pitch_deg: float = -65.0
@export var max_pitch_deg: float = -12.0

@export_group("Screen Shake")
@export var max_shake_offset: Vector2 = Vector2(0.32, 0.22)
@export var trauma_decay: float = 2.6
@export var shake_frequency: float = 32.0

@export_group("Free Camera Controls")
@export var pan_speed: float = 14.0
@export var drag_pan_sensitivity: float = 0.025

@onready var _yaw_pivot: Node3D = $YawPivot
@onready var _pitch_pivot: Node3D = $YawPivot/PitchPivot
@onready var _camera: Camera3D = $YawPivot/PitchPivot/Camera3D

var trauma: float = 0.0

var _target_distance: float = 5.4
var _action_zoom_offset: float = 0.0
var _zoom_punch: float = 0.0
var _target_ortho_size: float = 12.0
var _home_position: Vector3 = Vector3.ZERO
var _is_dragging: bool = false
var _noise: FastNoiseLite = FastNoiseLite.new()
var _last_ticks_usec: int = 0


func _ready() -> void:
	_home_position = global_position
	_target_distance = clampf(default_distance, min_distance, max_distance)
	_noise.seed = randi()
	_noise.frequency = 1.0
	_last_ticks_usec = Time.get_ticks_usec()
	if _camera:
		if _camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
			_camera.position.z = _target_distance
		else:
			_target_ortho_size = _camera.size
	if mouse_look_enabled and follow_target != null and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _exit_tree() -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func snap_to_target() -> void:
	if follow_target == null:
		return
	global_position = follow_target.global_position + Vector3(0.0, follow_height, 0.0)


func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)


## Temporary distance offset for heavy windups (negative = subtle zoom-in tension).
func set_action_zoom_offset(offset: float) -> void:
	_action_zoom_offset = clampf(offset, -1.8, 1.8)


## Instant camera recoil kick on heavy impacts (positive = outward punch, decays smoothly).
func punch_zoom(impulse: float) -> void:
	_zoom_punch = clampf(_zoom_punch + impulse, -1.5, 1.8)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mouse_look_enabled and follow_target != null and not get_tree().paused:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_adjust_zoom(-zoom_step)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_adjust_zoom(zoom_step)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_is_dragging = mb.pressed
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if follow_target != null:
			var free_look := mouse_look_enabled and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			if free_look or _is_dragging:
				var sens := mouse_sensitivity if free_look else orbit_sensitivity
				var y_sign := 1.0 if invert_y else -1.0
				_yaw_pivot.rotate_y(-mm.relative.x * sens)
				var next_pitch := _pitch_pivot.rotation.x + mm.relative.y * sens * y_sign
				_pitch_pivot.rotation.x = clampf(next_pitch, deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))
		elif _is_dragging:
			var right := _get_iso_right()
			var forward := _get_iso_forward()
			global_position -= right * mm.relative.x * drag_pan_sensitivity
			global_position += forward * mm.relative.y * drag_pan_sensitivity
	elif event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.physical_keycode == KEY_R and follow_target == null:
			global_position = _home_position


func _process(delta: float) -> void:
	_update_shake()

	if _camera:
		_zoom_punch = lerpf(_zoom_punch, 0.0, 1.0 - exp(-11.0 * delta))
		var t := 1.0 - exp(-zoom_smoothing * delta)
		if _camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
			var desired_dist := clampf(_target_distance + _action_zoom_offset + _zoom_punch, min_distance * 0.75, max_distance * 1.15)
			_camera.position.z = lerpf(_camera.position.z, desired_dist, t)
		else:
			var desired_ortho := clampf(_target_ortho_size + (_action_zoom_offset + _zoom_punch) * 1.4, 5.0, 34.0)
			_camera.size = lerpf(_camera.size, desired_ortho, t)

	if follow_target != null:
		var orbit_dir := 0.0
		if Input.is_physical_key_pressed(KEY_Q):
			orbit_dir += 1.0
		if Input.is_physical_key_pressed(KEY_E):
			orbit_dir -= 1.0
		if orbit_dir != 0.0:
			_yaw_pivot.rotate_y(orbit_dir * key_orbit_speed * delta)

		var desired := follow_target.global_position + Vector3(0.0, follow_height, 0.0)
		global_position = global_position.lerp(desired, 1.0 - exp(-follow_smoothing * delta))
		return

	var move_input := Vector2.ZERO
	if Input.is_action_pressed("ui_right") or Input.is_physical_key_pressed(KEY_D):
		move_input.x += 1.0
	if Input.is_action_pressed("ui_left") or Input.is_physical_key_pressed(KEY_A):
		move_input.x -= 1.0
	if Input.is_action_pressed("ui_up") or Input.is_physical_key_pressed(KEY_W):
		move_input.y += 1.0
	if Input.is_action_pressed("ui_down") or Input.is_physical_key_pressed(KEY_S):
		move_input.y -= 1.0

	if move_input.length_squared() > 0.0:
		move_input = move_input.normalized()
		var world_dir := _get_iso_right() * move_input.x + _get_iso_forward() * move_input.y
		global_position += world_dir * pan_speed * delta


func _update_shake() -> void:
	var now := Time.get_ticks_usec()
	var real_delta := (now - _last_ticks_usec) / 1_000_000.0
	_last_ticks_usec = now

	if _camera == null:
		return
	if trauma <= 0.0:
		_camera.h_offset = 0.0
		_camera.v_offset = 0.0
		return

	trauma = maxf(trauma - trauma_decay * real_delta, 0.0)
	var strength := trauma * trauma
	var sample_t := now / 1_000_000.0 * shake_frequency
	_camera.h_offset = max_shake_offset.x * strength * _noise.get_noise_2d(sample_t, 0.0)
	_camera.v_offset = max_shake_offset.y * strength * _noise.get_noise_2d(0.0, sample_t + 100.0)


func _adjust_zoom(delta_zoom: float) -> void:
	if _camera and _camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		_target_distance = clampf(_target_distance + delta_zoom, min_distance, max_distance)
	else:
		_target_ortho_size = clampf(_target_ortho_size + delta_zoom * 2.0, 6.0, 32.0)


func _get_iso_right() -> Vector3:
	var right := _yaw_pivot.global_basis.x
	right.y = 0.0
	return right.normalized()


func _get_iso_forward() -> Vector3:
	var forward := -_yaw_pivot.global_basis.z
	forward.y = 0.0
	return forward.normalized()
