class_name DodgeVfx3D
extends Node3D

## Always-on Shift Dodge VFX inspired by Sprite Fusion's Dash & Blink:
## - Spawns 3 translucent cyan-cobalt 3D afterimage silhouette ghosts along the
##   dodge path that dissolve cleanly as you dash through danger.
## - Streams twin sleek HDR speed ribbons from the player's shoulders during
##   the dodge plus a crisp takeoff floor dust ring.

const TRAIL_SHADER: Shader = preload("res://vfx/pickup/pickup_trail.gdshader")
const RING_SHADER: Shader = preload("res://vfx/pickup/pickup_ring.gdshader")

const COLOR_HEAD := Color(0.84, 1.0, 1.0)
const COLOR_MID := Color(0.32, 0.82, 1.0)
const COLOR_TAIL := Color(0.22, 0.35, 0.92)

var target: Node3D
var duration: float = 0.28

var _elapsed: float = 0.0
var _next_ghost_time: float = 0.0
var _ghosts: Array[Dictionary] = []
var _trail_a: Array[Vector3] = []
var _trail_b: Array[Vector3] = []
var _ribbon_a: MeshInstance3D
var _ribbon_b: MeshInstance3D
var _ribbon_mat: ShaderMaterial
var _takeoff_ring: MeshInstance3D
var _takeoff_mat: ShaderMaterial
var _spawn_pos: Vector3 = Vector3.ZERO

static var _ghost_mesh_cache: CapsuleMesh
static var _quad_cache: QuadMesh


static func spawn(parent: Node, actor: Node3D, dodge_dur: float = 0.28) -> DodgeVfx3D:
	var fx := DodgeVfx3D.new()
	fx.target = actor
	fx.duration = maxf(dodge_dur, 0.12)
	if is_instance_valid(actor):
		fx._spawn_pos = actor.global_position
	parent.add_child(fx)
	fx.global_position = fx._spawn_pos
	return fx


func _ready() -> void:
	global_position = _spawn_pos
	if _ghost_mesh_cache == null:
		_ghost_mesh_cache = CapsuleMesh.new()
		_ghost_mesh_cache.radius = 0.32
		_ghost_mesh_cache.height = 1.58
		_ghost_mesh_cache.radial_segments = 12
		_ghost_mesh_cache.rings = 4
	if _quad_cache == null:
		_quad_cache = QuadMesh.new()
		_quad_cache.size = Vector2(2.0, 2.0)

	_ribbon_mat = ShaderMaterial.new()
	_ribbon_mat.shader = TRAIL_SHADER
	_ribbon_mat.set_shader_parameter(&"head_color", COLOR_HEAD)
	_ribbon_mat.set_shader_parameter(&"mid_color", COLOR_MID)
	_ribbon_mat.set_shader_parameter(&"tail_color", COLOR_TAIL)
	_ribbon_mat.set_shader_parameter(&"hdr_boost", 2.1)
	_ribbon_mat.set_shader_parameter(&"opacity", 0.78)

	_ribbon_a = MeshInstance3D.new()
	_ribbon_a.material_override = _ribbon_mat
	_ribbon_a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ribbon_a)

	_ribbon_b = MeshInstance3D.new()
	_ribbon_b.material_override = _ribbon_mat
	_ribbon_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ribbon_b)

	# Crisp cyan takeoff floor burst ring.
	_takeoff_ring = MeshInstance3D.new()
	_takeoff_ring.mesh = _quad_cache
	_takeoff_ring.rotation.x = -PI * 0.5
	_takeoff_ring.position = Vector3(0.0, 0.08, 0.0)
	_takeoff_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_takeoff_mat = ShaderMaterial.new()
	_takeoff_mat.shader = RING_SHADER
	_takeoff_mat.set_shader_parameter(&"early_color", COLOR_HEAD)
	_takeoff_mat.set_shader_parameter(&"late_color", COLOR_MID)
	_takeoff_mat.set_shader_parameter(&"rim_color", COLOR_TAIL)
	_takeoff_mat.set_shader_parameter(&"hdr_boost", 2.0)
	_takeoff_ring.material_override = _takeoff_mat
	add_child(_takeoff_ring)

	_spawn_ghost()
	_next_ghost_time = 0.07


func _process(delta: float) -> void:
	_elapsed += delta

	if _elapsed < 0.24:
		_takeoff_ring.visible = true
		_takeoff_mat.set_shader_parameter(&"progress", clampf(_elapsed / 0.24, 0.0, 1.0))
	else:
		_takeoff_ring.visible = false

	var active := _elapsed <= duration and is_instance_valid(target)
	if active:
		if _elapsed >= _next_ghost_time and _ghosts.size() < 4:
			_spawn_ghost()
			_next_ghost_time += 0.075

		var p := to_local(target.global_position)
		_trail_a.push_front(p + Vector3(0.0, 1.25, 0.0))
		_trail_b.push_front(p + Vector3(0.0, 0.55, 0.0))
		if _trail_a.size() > 9:
			_trail_a.pop_back()
		if _trail_b.size() > 9:
			_trail_b.pop_back()
	else:
		if not _trail_a.is_empty():
			_trail_a.pop_back()
		if not _trail_b.is_empty():
			_trail_b.pop_back()

	_rebuild_ribbon(_ribbon_a, _trail_a, 0.065)
	_rebuild_ribbon(_ribbon_b, _trail_b, 0.055)

	for i in range(_ghosts.size() - 1, -1, -1):
		var g: Dictionary = _ghosts[i]
		var life := float(g["life"]) - delta
		var mi := g["node"] as MeshInstance3D
		if life <= 0.0 or not is_instance_valid(mi):
			if is_instance_valid(mi):
				mi.queue_free()
			_ghosts.remove_at(i)
			continue
		g["life"] = life
		var k := clampf(life / float(g["max"]), 0.0, 1.0)
		var mat := g["mat"] as StandardMaterial3D
		mat.albedo_color = Color(0.45, 1.45, 2.5, k * 0.48)
		mi.scale = Vector3(lerpf(0.65, 1.0, k), lerpf(1.12, 1.0, k), lerpf(0.65, 1.0, k))

	if not active and _trail_a.is_empty() and _ghosts.is_empty() and _elapsed >= 0.30:
		queue_free()


func _spawn_ghost() -> void:
	if not is_instance_valid(target):
		return
	var mi := MeshInstance3D.new()
	mi.mesh = _ghost_mesh_cache
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.55, 1.75, 2.8, 0.48)
	mi.material_override = mat
	add_child(mi)
	mi.global_position = target.global_position + Vector3(0.0, 0.82, 0.0)
	_ghosts.append({
		"node": mi,
		"mat": mat,
		"life": 0.24,
		"max": 0.24,
	})


func _rebuild_ribbon(mesh_node: MeshInstance3D, pts: Array[Vector3], half_w: float) -> void:
	var count := pts.size()
	if count < 2:
		mesh_node.visible = false
		return
	mesh_node.visible = true
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in count:
		var u := float(i) / float(count - 1)
		var w := half_w * lerpf(1.0, 0.12, u)
		verts.append(pts[i] + Vector3(0.0, w, 0.0))
		verts.append(pts[i] - Vector3(0.0, w, 0.0))
		uvs.append(Vector2(u, 0.0))
		uvs.append(Vector2(u, 1.0))
	for i in range(count - 1):
		var v := i * 2
		indices.append_array([v, v + 1, v + 2, v + 1, v + 3, v + 2])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = indices
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh_node.mesh = m
