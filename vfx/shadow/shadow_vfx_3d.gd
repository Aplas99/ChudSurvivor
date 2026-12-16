class_name ShadowVfx3D
extends Node3D

## Reusable League of Legends / Image 2 Shadow Effect controller.
## Backed by editable `res://vfx/shadow/shadow_vfx_3d.tscn`, `mat_shadow_coat.tres`,
## and `mat_shadow_vortex.tres` so you can tweak the shader noise, colors, and
## ShadowWisps GPUParticles3D live in the Godot Editor!

const SHADOW_SCENE_PATH := "res://vfx/shadow/shadow_vfx_3d.tscn"
const COAT_MAT_RES: ShaderMaterial = preload("res://vfx/shadow/mat_shadow_coat.tres")
const VORTEX_MAT_RES: ShaderMaterial = preload("res://vfx/shadow/mat_shadow_vortex.tres")

@export var vortex_radius: float = 2.4
@export var duration: float = 0.0 # 0 = persistent until removed / stop()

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
	var scene := load(SHADOW_SCENE_PATH) as PackedScene
	var fx := (scene.instantiate() as ShadowVfx3D) if scene else ShadowVfx3D.new()
	fx.name = &"ShadowVfx"
	fx.vortex_radius = radius
	fx.duration = effect_duration
	actor.add_child(fx)
	return fx


func _ready() -> void:
	_cache_owner_meshes()
	_bind_or_build_visuals()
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

	if _vortex_mesh and _vortex_mat:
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
		return # Don't coat non-actor preview station parents like VfxGym stations.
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


func _bind_or_build_visuals() -> void:
	_coat_mat = COAT_MAT_RES.duplicate() as ShaderMaterial
	_coat_mat.set_shader_parameter(&"intensity", 0.0)

	_vortex_mesh = get_node_or_null(^"GroundVortex") as MeshInstance3D
	if _vortex_mesh == null:
		_vortex_mesh = MeshInstance3D.new()
		_vortex_mesh.name = &"GroundVortex"
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		_vortex_mesh.mesh = quad
		_vortex_mesh.rotation.x = -PI * 0.5
		_vortex_mesh.position = Vector3(0.0, 0.06, 0.0)
		_vortex_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_vortex_mesh)
	var src_v := _vortex_mesh.material_override as ShaderMaterial
	_vortex_mat = (src_v if src_v else VORTEX_MAT_RES).duplicate() as ShaderMaterial
	_vortex_mesh.material_override = _vortex_mat

	_wisps = get_node_or_null(^"ShadowWisps") as GPUParticles3D
