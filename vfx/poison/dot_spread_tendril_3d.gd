class_name DotSpreadTendril3D
extends Node3D

## League of Legends / Image 4 flowing Poison / DoT Spread Tendril.
## Backed by editable `res://vfx/poison/dot_spread_tendril_3d.tscn` (RibbonMesh,
## HeadOrb, ToxicFlecks GPUParticles3D) and `mat_poison_tendril.tres` so you can
## tweak noise textures, particle spread, and colors live in the Godot Editor!

const TENDRIL_SCENE_PATH := "res://vfx/poison/dot_spread_tendril_3d.tscn"
const TENDRIL_MAT_RES: ShaderMaterial = preload("res://vfx/poison/mat_poison_tendril.tres")

enum Style {
	POISON,
	BURN,
	SHADOW,
}

const TRAIL_SAMPLES := 14

var _start_pos: Vector3 = Vector3.ZERO
var _end_pos: Vector3 = Vector3.ZERO
var _target_node: Node3D
var _style: Style = Style.POISON
var _duration: float = 0.38
var _elapsed: float = 0.0
var _wave_axis: Vector3 = Vector3.UP
var _wave_side: Vector3 = Vector3.RIGHT
var _wave_phase: float = 0.0
var _arrived: bool = false
var _is_live_flight: bool = false

var _trail_pts: Array[Vector3] = []
var _ribbon_mesh: MeshInstance3D
var _ribbon_mat: ShaderMaterial
var _head_orb: MeshInstance3D
var _head_mat: StandardMaterial3D
var _flecks: GPUParticles3D


static func spawn(
		parent: Node,
		from_pos: Vector3,
		to_target: Node3D,
		tendril_style: Style = Style.POISON,
		travel_time: float = 0.38
) -> DotSpreadTendril3D:
	if parent == null or to_target == null:
		return null
	var scene := load(TENDRIL_SCENE_PATH) as PackedScene
	var fx := (scene.instantiate() as DotSpreadTendril3D) if scene else DotSpreadTendril3D.new()
	fx._start_pos = from_pos
	fx._target_node = to_target
	fx._end_pos = to_target.global_position + Vector3(0.0, 0.95, 0.0)
	fx._style = tendril_style
	fx._duration = maxf(travel_time, 0.16)
	fx._wave_phase = randf_range(0.0, TAU)
	fx._is_live_flight = true
	parent.add_child(fx)
	fx.global_position = from_pos
	return fx


func _ready() -> void:
	if _is_live_flight:
		global_position = _start_pos
	var dir := (_end_pos - _start_pos).normalized()
	if dir.length_squared() < 0.001:
		dir = Vector3.FORWARD
	var ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
	_wave_side = dir.cross(ref).normalized()
	_wave_axis = _wave_side.cross(dir).normalized()

	var cols := _get_colors(_style)

	_ribbon_mesh = get_node_or_null(^"RibbonMesh") as MeshInstance3D
	if _ribbon_mesh == null:
		_ribbon_mesh = MeshInstance3D.new()
		_ribbon_mesh.name = &"RibbonMesh"
		_ribbon_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ribbon_mesh)
	var src_r := _ribbon_mesh.material_override as ShaderMaterial
	_ribbon_mat = (src_r if src_r else TENDRIL_MAT_RES).duplicate() as ShaderMaterial
	_ribbon_mat.set_shader_parameter(&"head_color", cols[0])
	_ribbon_mat.set_shader_parameter(&"mid_color", cols[1])
	_ribbon_mat.set_shader_parameter(&"tail_dark", cols[2])
	_ribbon_mesh.material_override = _ribbon_mat

	_head_orb = get_node_or_null(^"HeadOrb") as MeshInstance3D
	if _head_orb:
		var src_h := _head_orb.material_override as StandardMaterial3D
		_head_mat = (src_h.duplicate() as StandardMaterial3D) if src_h else StandardMaterial3D.new()
		_head_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_head_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_head_mat.albedo_color = Color(cols[0].r * 2.4, cols[0].g * 2.4, cols[0].b * 2.4, 0.95)
		_head_orb.material_override = _head_mat

	_flecks = get_node_or_null(^"ToxicFlecks") as GPUParticles3D
	if _flecks and _flecks.process_material is ParticleProcessMaterial:
		var proc := (_flecks.process_material as ParticleProcessMaterial).duplicate() as ParticleProcessMaterial
		if _is_live_flight:
			proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			proc.emission_sphere_radius = 0.16
		var grad := Gradient.new()
		grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
		grad.colors = PackedColorArray([
			Color(cols[0].r, cols[0].g, cols[0].b, 0.95),
			Color(cols[1].r, cols[1].g, cols[1].b, 0.72),
			Color(cols[2].r, cols[2].g, cols[2].b, 0.0),
		])
		var gt := GradientTexture1D.new()
		gt.gradient = grad
		proc.color_ramp = gt
		_flecks.process_material = proc

	if _is_live_flight:
		_trail_pts.append(Vector3.ZERO)


func _process(delta: float) -> void:
	if not _is_live_flight:
		return # Static preview mode when opened directly in editor / vfx_gym!

	_elapsed += delta
	if is_instance_valid(_target_node):
		_end_pos = _target_node.global_position + Vector3(0.0, 0.95, 0.0)

	var u := clampf(_elapsed / _duration, 0.0, 1.0)
	if not _arrived:
		var base_world := _start_pos.lerp(_end_pos, u)
		var env := sin(u * PI)
		var wave_s := sin(u * TAU * 1.65 + _wave_phase) * 0.36 * env
		var wave_y := cos(u * TAU * 1.2 + _wave_phase) * 0.24 * env + 0.32 * env
		var head_world := base_world + _wave_side * wave_s + _wave_axis * wave_y
		var head_local := to_local(head_world)

		if _head_orb:
			_head_orb.position = head_local
		if _flecks:
			_flecks.position = head_local
		_trail_pts.push_front(head_local)
		if _trail_pts.size() > TRAIL_SAMPLES:
			_trail_pts.pop_back()

		if u >= 1.0:
			_arrived = true
			if _head_orb:
				_head_orb.visible = false
			if _flecks:
				_flecks.emitting = false
	else:
		if not _trail_pts.is_empty():
			_trail_pts.pop_back()
		var fade := clampf(1.0 - (_elapsed - _duration) / 0.24, 0.0, 1.0)
		_ribbon_mat.set_shader_parameter(&"opacity", fade)

	_rebuild_ribbon()

	if _arrived and _trail_pts.is_empty() and _elapsed >= _duration + 0.50:
		queue_free()


func _rebuild_ribbon() -> void:
	var count := _trail_pts.size()
	if count < 2:
		_ribbon_mesh.visible = false
		return
	_ribbon_mesh.visible = true

	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var half_w := 0.32

	for plane_idx in 2:
		var base_v := verts.size()
		var prev_side := Vector3.ZERO
		for i in count:
			var u := float(i) / float(count - 1)
			var tangent: Vector3
			if i == 0:
				tangent = _trail_pts[0] - _trail_pts[1]
			elif i == count - 1:
				tangent = _trail_pts[count - 2] - _trail_pts[count - 1]
			else:
				tangent = _trail_pts[i - 1] - _trail_pts[i + 1]
			var t_dir := tangent.normalized() if tangent.length_squared() > 0.00001 else Vector3.FORWARD
			var ref := Vector3.UP if absf(t_dir.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
			var sa := t_dir.cross(ref).normalized()
			var sb := t_dir.cross(sa).normalized()
			var side := sa if plane_idx == 0 else sb
			if prev_side.length_squared() > 0.0 and side.dot(prev_side) < 0.0:
				side = -side
			prev_side = side

			var w := half_w * lerpf(0.75, 1.2, u)
			verts.append(_trail_pts[i] - side * w)
			verts.append(_trail_pts[i] + side * w)
			uvs.append(Vector2(u, 0.0))
			uvs.append(Vector2(u, 1.0))
		for i in range(count - 1):
			var v := base_v + i * 2
			indices.append_array([v, v + 1, v + 2, v + 1, v + 3, v + 2])

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = indices
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_ribbon_mesh.mesh = m


static func _get_colors(s: Style) -> Array[Color]:
	match s:
		Style.BURN:
			return [Color(1.0, 0.90, 0.35), Color(1.0, 0.44, 0.10), Color(0.22, 0.05, 0.02)]
		Style.SHADOW:
			return [Color(0.88, 0.68, 1.0), Color(0.48, 0.16, 0.95), Color(0.08, 0.02, 0.18)]
		_:
			return [Color(0.78, 1.0, 0.22), Color(0.14, 0.82, 0.24), Color(0.03, 0.14, 0.05)]
