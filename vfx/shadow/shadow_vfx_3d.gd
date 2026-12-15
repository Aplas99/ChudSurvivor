class_name ShadowVfx3D
extends Node3D

## Reusable League of Legends / Image 2 Shadow Effect controller.
## Wraps any character in `shadow_coat.gdshader` (`material_overlay`), places a
## polar-swirling purple shadow vortex beneath their feet, and emits sparse
## rising dark-violet GPUParticles3D wisps.

const COAT_SHADER: Shader = preload("res://vfx/shadow/shadow_coat.gdshader")
const VORTEX_SHADER: Shader = preload("res://vfx/shadow/shadow_vortex.gdshader")

var vortex_radius: float = 2.4
var duration: float = 0.0 # 0 = persistent until removed / stop()

var _elapsed: float = 0.0
var _stopping: bool = false
var _fade: float = 0.0
var _target_meshes: Array[MeshInstance3D] = []
var _coat_mat: ShaderMaterial
var _vortex_mesh: MeshInstance3D
var _vortex_mat: ShaderMaterial
var _wisps: GPUParticles3D


static func attach(actor: Node3D, radius: float = 2.4, effect_duration: float = 0.0) -> ShadowVfx3D:
	if actor == null:
		return null
	var existing := actor.get_node_or_null(^"ShadowVfx") as ShadowVfx3D
	if existing != null:
		existing.vortex_radius = radius
		existing.duration = effect_duration
		existing._elapsed = 0.0
		existing._stopping = false
		return existing
	var fx := ShadowVfx3D.new()
	fx.name = &"ShadowVfx"
	fx.vortex_radius = radius
	fx.duration = effect_duration
	actor.add_child(fx)
	return fx


func _ready() -> void:
	_cache_owner_meshes()
	_build_visuals()
	_apply_coat(true)


func _exit_tree() -> void:
	_apply_coat(false)


func stop() -> void:
	_stopping = true
	if _wisps:
		_wisps.emitting = false


func _process(delta: float) -> void:
	_elapsed += delta
	if duration > 0.0 and _elapsed >= duration:
		stop()

	var target_fade := 0.0 if _stopping else 1.0
	_fade = move_toward(_fade, target_fade, delta * (6.0 if not _stopping else 4.0))

	if _coat_mat:
		_coat_mat.set_shader_parameter(&"intensity", _fade)
	if not _stopping and _fade > 0.05:
		_apply_coat(true)

	if _vortex_mesh:
		var sc := vortex_radius * 2.0 * lerpf(0.7, 1.0, _fade)
		_vortex_mesh.scale = Vector3(sc, sc, 1.0)
		_vortex_mat.set_shader_parameter(&"opacity", _fade * 0.92)

	if _stopping and _fade <= 0.01:
		_apply_coat(false)
		queue_free()


func _cache_owner_meshes() -> void:
	_target_meshes.clear()
	var actor := get_parent()
	if actor == null:
		return
	var root_node: Node = actor.get_node_or_null(^"ModelPivot")
	if root_node == null:
		root_node = actor
	for child in root_node.find_children("*", "MeshInstance3D", true, false):
		if child is SlashEffect or self.is_ancestor_of(child):
			continue
		_target_meshes.append(child as MeshInstance3D)


func _apply_coat(enabled: bool) -> void:
	for mi in _target_meshes:
		if not is_instance_valid(mi):
			continue
		if enabled:
			if mi.material_overlay == null:
				mi.material_overlay = _coat_mat
		elif mi.material_overlay == _coat_mat:
			mi.material_overlay = null


func _build_visuals() -> void:
	_coat_mat = ShaderMaterial.new()
	_coat_mat.shader = COAT_SHADER
	_coat_mat.set_shader_parameter(&"intensity", 0.0)

	_vortex_mesh = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_vortex_mesh.mesh = quad
	_vortex_mesh.rotation.x = -PI * 0.5
	_vortex_mesh.position = Vector3(0.0, 0.06, 0.0)
	_vortex_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vortex_mat = ShaderMaterial.new()
	_vortex_mat.shader = VORTEX_SHADER
	_vortex_mesh.material_override = _vortex_mat
	add_child(_vortex_mesh)

	# Sparse rising purple shadow motes (GPUParticles3D).
	_wisps = GPUParticles3D.new()
	_wisps.amount = 14
	_wisps.lifetime = 1.25
	_wisps.position = Vector3(0.0, 0.65, 0.0)
	_wisps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var proc := ParticleProcessMaterial.new()
	proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	proc.emission_ring_axis = Vector3.UP
	proc.emission_ring_radius = 0.55
	proc.emission_ring_inner_radius = 0.15
	proc.emission_ring_height = 0.45
	proc.direction = Vector3.UP
	proc.spread = 20.0
	proc.initial_velocity_min = 0.75
	proc.initial_velocity_max = 1.55
	proc.gravity = Vector3.ZERO
	proc.scale_min = 0.55
	proc.scale_max = 1.15

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
	grad.colors = PackedColorArray([
		Color(0.92, 0.76, 1.0, 0.0),
		Color(0.62, 0.25, 1.0, 0.85),
		Color(0.18, 0.04, 0.42, 0.0),
	])
	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = grad
	proc.color_ramp = grad_tex
	_wisps.process_material = proc

	var mote_quad := QuadMesh.new()
	mote_quad.size = Vector2(0.12, 0.26)
	var mote_mat := StandardMaterial3D.new()
	mote_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mote_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mote_mat.vertex_color_use_as_albedo = true
	mote_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mote_mat.billboard_keep_scale = true
	mote_quad.material = mote_mat
	_wisps.draw_pass_1 = mote_quad
	add_child(_wisps)
