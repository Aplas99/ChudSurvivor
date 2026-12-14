class_name SlashEffect
extends MeshInstance3D

## One weapon slash (see SlashData): the leading edge sweeps along the mesh,
## the slash holds, then erodes away and frees itself. Runs on scaled time and
## on its owner's time scale, so slow motion and the owner's hit stop hold it.

var data: SlashData
## The owner's time scale; null = only global time.
var time: TimeScaleComponent
## Frames since spawning, at AttackData.FPS.
var _frame := 0.0


## Spawns `slash` under `parent` (the character's ModelPivot), placed in the
## model's space. `owner_time` makes it hold during its owner's hit stop.
static func spawn(parent: Node3D, slash: SlashData,
		owner_time: TimeScaleComponent = null) -> SlashEffect:
	var effect := SlashEffect.new()
	effect.data = slash
	effect.time = owner_time
	effect.mesh = slash.get_mesh()
	effect.material_override = slash.get_material()
	effect.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	effect.position = slash.position
	effect.rotation_degrees = slash.rotation_degrees
	effect.scale = slash.scale
	effect.set_instance_shader_parameter(&"seed", randf())
	effect._update_shader()
	parent.add_child(effect)
	return effect


func _process(delta: float) -> void:
	if is_instance_valid(time):
		delta *= time.scale
	_frame += delta * AttackData.FPS
	if _frame >= data.get_lifetime_frames():
		queue_free()
		return
	_update_shader()


func _update_shader() -> void:
	var progress := 1.0
	if data.sweep_frames > 0:
		progress = clampf(_frame / data.sweep_frames, 0.0, 1.0)

	var erode_start := data.sweep_frames + data.hold_frames
	var erode := 0.0
	if _frame >= erode_start:
		erode = 1.0 if data.erode_frames <= 0 \
			else clampf((_frame - erode_start) / data.erode_frames, 0.0, 1.0)

	set_instance_shader_parameter(&"progress", progress)
	set_instance_shader_parameter(&"erode", erode)
