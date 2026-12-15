class_name DotSpreadTendril3D
extends Node3D

## League of Legends / Image 4 flowing Poison / DoT Spread Tendril.
## Slithers along a wavy sine-curved 3D path from one enemy to the next with a
## bright glowing head, shredded wispy ribbon tail, and GPUParticles3D flecks.
## Reusable across Poison (lime green), Burn (ember orange), and Shadow (purple).

const TENDRIL_SHADER: Shader = preload("res://vfx/poison/poison_tendril.gdshader")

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
	var fx := DotSpreadTendril3D.new()
	fx._start_pos = from_pos
	fx._target_node = to_target
	fx._end_pos = to_target.global_position + Vector3(0.0, 0.95, 0.0)
	fx._style = tendril_style
	fx._duration = maxf(travel_time, 0.16)
	fx._wave_phase = randf_range(0.0, TAU)
	parent.add_child(fx)
	fx.global_position = from_pos
	return fx


func _ready() -> void:
	global_position = _start_pos
	var dir := (_end_pos - _start_pos).normalized()
	if dir.length_squared() < 0.001:
		dir = Vector3.FORWARD
	var ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
	_wave_side = dir.cross(ref).normalized()
	_wave_axis = _wave_side.cross(dir).normalized()

	var cols := _get_colors(_style)

	_ribbon_mesh = MeshInstance3D.new()
	_ribbon_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ribbon_mat = ShaderMaterial.new()
	_ribbon_mat.shader = TENDRIL_SHADER
	_ribbon_mat.set_shader_parameter(&"head_color", cols[0])
	_ribbon_mat.set_shader_parameter(&"mid_color", cols[1])
	_ribbon_mat.set_shader_parameter(&"tail_dark", cols[2])
	_ribbon_mesh.material_override = _ribbon_mat
	add_child(_ribbon_mesh)

	# Glowing elongated head bulb (matches the bright green head of Image 4).
	_head_orb = MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.13
	sph.height = 0.34
	sph.radial_segments = 10
	sph.rings = 5
	_head_orb.mesh = sph
	_head_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_head_mat = StandardMaterial3D.new()
	_head_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_head_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_head_mat.albedo_color = Color(cols[0].r * 2.4, cols[0].g * 2.4, cols[0].b * 2.4, 0.95)
	_head_orb.material_override = _head_mat
	add_child(_head_orb)

	# Organic drifting flecks trailing off the toxic tendril (GPUParticles3D).
	_flecks = GPUParticles3D.new()
	_flecks.amount = 16
	_flecks.lifetime = 0.45
	_flecks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var proc := ParticleProcessMaterial.new()
	proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	proc.emission_sphere_radius = 0.16
	proc.direction = Vector3.UP
	proc.spread = 180.0
	proc.initial_velocity_min = 0.35
	proc.initial_velocity_max = 1.15
	proc.gravity = Vector3(0.0, -0.6, 0.0)
	proc.scale_min = 0.55
	proc.scale_max = 1.25

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	grad.colors = PackedColorArray([
		Color(cols[0].r, cols[0].g, cols[0].b, 0.95),
		Color(cols[1].r, cols[1].g, cols[1].b, 0.72),
		Color(cols[2].r, cols[2].g, cols[2].b, 0.0),
	])
	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = grad
	proc.color_ramp = grad_tex
	_flecks.process_material = proc

	var fleck_mesh := BoxMesh.new()
	fleck_mesh.size = Vector3(0.07, 0.07, 0.03)
	var fleck_mat := StandardMaterial3D.new()
	fleck_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fleck_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fleck_mat.vertex_color_use_as_albedo = true
	fleck_mesh.material = fleck_mat
	_flecks.draw_pass_1 = fleck_mesh
	add_child(_flecks)

	_trail_pts.append(Vector3.ZERO)


func _process(delta: float) -> void:
	_elapsed += delta
	if is_instance_valid(_target_node):
		_end_pos = _target_node.global_position + Vector3(0.0, 0.95, 0.0)

	var u := clampf(_elapsed / _duration, 0.0, 1.0)
	if not _arrived:
		var base_world := _start_pos.lerp(_end_pos, u)
		# Slithering sine-wave undulation peaking mid-flight and zeroing at endpoints.
		var env := sin(u * PI)
		var wave_s := sin(u * TAU * 1.65 + _wave_phase) * 0.36 * env
		var wave_y := cos(u * TAU * 1.2 + _wave_phase) * 0.24 * env + 0.32 * env
		var head_world := base_world + _wave_side * wave_s + _wave_axis * wave_y
		var head_local := to_local(head_world)

		_head_orb.position = head_local
		_flecks.position = head_local
		_trail_pts.push_front(head_local)
		if _trail_pts.size() > TRAIL_SAMPLES:
			_trail_pts.pop_back()

		if u >= 1.0:
			_arrived = true
			_head_orb.visible = false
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
