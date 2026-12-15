class_name ShatterBurst3D
extends Node3D

## 3D SHATTER elemental reaction VFX built from Sprite Fusion's `ice.ts` `shatter()`:
## - Blinding icy flash + expanding jagged frost shockwave ring on the floor.
## - Tumbling faceted 3D ice chunks flying outward with gravity & bounce.
## - High-speed 3D ice shard lances visibly streaking from the shattered target
##   into every nearby enemy hit by SHATTER shards, bursting with frost sparkles!

const ICE_SHADER: Shader = preload("res://vfx/ice/ice_crystal.gdshader")
const RING_SHADER: Shader = preload("res://vfx/pickup/pickup_ring.gdshader")
const STAR_SHADER: Shader = preload("res://vfx/pickup/pickup_star.gdshader")

const GRAVITY := 14.5

var _spawn_pos: Vector3 = Vector3.ZERO
var _ground_y: float = 0.0
var _shard_targets: Array[Vector3] = []
var _elapsed: float = 0.0

var _flash_orb: MeshInstance3D
var _flash_mat: StandardMaterial3D
var _ring_mesh: MeshInstance3D
var _ring_mat: ShaderMaterial
var _light: OmniLight3D
var _chunks: Array[Dictionary] = []
var _lances: Array[Dictionary] = []
var _sparkles: Array[Dictionary] = []

static var _chunk_mesh_cache: ArrayMesh
static var _lance_mesh_cache: ArrayMesh
static var _quad_cache: QuadMesh


static func spawn(
		parent: Node,
		origin: Vector3,
		nearby_targets: Array[Node3D] = [],
		floor_y: float = 0.0
) -> ShatterBurst3D:
	var fx := ShatterBurst3D.new()
	fx._spawn_pos = origin
	fx._ground_y = floor_y
	for t in nearby_targets:
		if is_instance_valid(t):
			fx._shard_targets.append(t.global_position + Vector3(0.0, 0.95, 0.0))
	parent.add_child(fx)
	fx.global_position = origin
	return fx


func _ready() -> void:
	global_position = _spawn_pos
	_ensure_meshes()
	_build_core_and_ring()
	_spawn_ice_chunks()
	_spawn_target_lances()
	_build_light()


func _process(delta: float) -> void:
	_elapsed += delta

	# Brief blinding frost core flash (0..0.11s).
	if _elapsed < 0.11:
		var t := _elapsed / 0.11
		_flash_orb.visible = true
		_flash_orb.scale = Vector3.ONE * lerpf(1.15, 0.12, t)
		_flash_mat.albedo_color.a = 1.0 - t * t
	else:
		_flash_orb.visible = false

	# Expanding jagged frost shockwave ring on the ground (0..0.38s).
	if _elapsed < 0.38:
		_ring_mesh.visible = true
		_ring_mat.set_shader_parameter(&"progress", clampf(_elapsed / 0.38, 0.0, 1.0))
	else:
		_ring_mesh.visible = false

	# Pulsing cyan light.
	_light.light_energy = 4.2 * exp(-_elapsed * 6.5)
	_light.visible = _light.light_energy > 0.04

	# Tumbling 3D ice debris chunks.
	for i in range(_chunks.size() - 1, -1, -1):
		var c: Dictionary = _chunks[i]
		var life := float(c["life"]) - delta
		var mi := c["node"] as MeshInstance3D
		if life <= 0.0 or not is_instance_valid(mi):
			if is_instance_valid(mi):
				mi.queue_free()
			_chunks.remove_at(i)
			continue
		c["life"] = life
		var vel := c["vel"] as Vector3
		vel.y -= GRAVITY * delta
		var next_p := mi.global_position + vel * delta
		if vel.y < 0.0 and next_p.y <= _ground_y + 0.08:
			next_p.y = _ground_y + 0.08
			vel.y = -vel.y * 0.38
			vel.x *= 0.65
			vel.z *= 0.65
		c["vel"] = vel
		mi.global_position = next_p
		mi.rotation += (c["spin"] as Vector3) * delta
		var k := clampf(life / float(c["max"]), 0.0, 1.0)
		mi.scale = (c["base_scale"] as Vector3) * clampf(k * 2.2, 0.05, 1.0)

	# Streaking 3D ice shard lances flying into nearby damaged enemies.
	for i in range(_lances.size() - 1, -1, -1):
		var l: Dictionary = _lances[i]
		var mi := l["node"] as MeshInstance3D
		var t := clampf((_elapsed - float(l["delay"])) / float(l["dur"]), 0.0, 1.0)
		if t <= 0.0:
			continue
		mi.visible = true
		var p0 := l["start"] as Vector3
		var p1 := l["end"] as Vector3
		var pos := p0.lerp(p1, t)
		mi.global_position = pos
		if t >= 1.0:
			_spawn_frost_sparkle(p1, 0.65)
			mi.queue_free()
			_lances.remove_at(i)

	# Impact frost star sparkles.
	for i in range(_sparkles.size() - 1, -1, -1):
		var s: Dictionary = _sparkles[i]
		var life := float(s["life"]) - delta
		var mi := s["node"] as MeshInstance3D
		if life <= 0.0 or not is_instance_valid(mi):
			if is_instance_valid(mi):
				mi.queue_free()
			_sparkles.remove_at(i)
			continue
		s["life"] = life
		var k := clampf(life / float(s["max"]), 0.0, 1.0)
		mi.scale = Vector3.ONE * (float(s["size"]) * (0.4 + 0.8 * sin(k * PI)))
		(s["mat"] as ShaderMaterial).set_shader_parameter(&"opacity", k)

	if _elapsed >= 0.95 and _chunks.is_empty() and _lances.is_empty() and _sparkles.is_empty():
		queue_free()


func _build_core_and_ring() -> void:
	_flash_orb = MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.42
	sph.height = 0.84
	sph.radial_segments = 12
	sph.rings = 6
	_flash_orb.mesh = sph
	_flash_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flash_mat.no_depth_test = true
	_flash_mat.albedo_color = Color(2.6, 3.6, 4.2, 0.95)
	_flash_orb.material_override = _flash_mat
	add_child(_flash_orb)

	_ring_mesh = MeshInstance3D.new()
	_ring_mesh.mesh = _quad_cache
	_ring_mesh.rotation.x = -PI * 0.5
	_ring_mesh.scale = Vector3(5.6, 5.6, 1.0)
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = RING_SHADER
	_ring_mat.set_shader_parameter(&"early_color", Color(1.0, 1.0, 1.0))
	_ring_mat.set_shader_parameter(&"late_color", Color(0.651, 0.925, 1.0))
	_ring_mat.set_shader_parameter(&"rim_color", Color(0.227, 0.545, 0.847))
	_ring_mat.set_shader_parameter(&"hdr_boost", 1.9)
	_ring_mesh.material_override = _ring_mat
	add_child(_ring_mesh)
	_ring_mesh.global_position = Vector3(_spawn_pos.x, _ground_y + 0.09, _spawn_pos.z)


func _spawn_ice_chunks() -> void:
	var ice_mat := ShaderMaterial.new()
	ice_mat.shader = ICE_SHADER
	ice_mat.set_shader_parameter(&"hdr_boost", 2.0)

	for i in 14:
		var mi := MeshInstance3D.new()
		mi.mesh = _chunk_mesh_cache
		mi.material_override = ice_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var a := (float(i) / 14.0) * TAU + randf_range(-0.25, 0.25)
		var elev := randf_range(0.18, 1.1)
		var spd := randf_range(3.2, 7.6)
		var vel := Vector3(cos(a) * cos(elev) * spd, sin(elev) * spd + 1.2, sin(a) * cos(elev) * spd)
		var base_s := Vector3(randf_range(0.7, 1.35), randf_range(0.8, 1.65), randf_range(0.7, 1.35))
		add_child(mi)
		mi.global_position = _spawn_pos + Vector3(randf_range(-0.25, 0.25), randf_range(-0.2, 0.35), randf_range(-0.25, 0.25))
		mi.scale = base_s
		_chunks.append({
			"node": mi,
			"vel": vel,
			"spin": Vector3(randf_range(-10.0, 10.0), randf_range(-10.0, 10.0), randf_range(-10.0, 10.0)),
			"base_scale": base_s,
			"life": randf_range(0.45, 0.82),
			"max": 0.82,
		})

	# Center frost sparkle burst.
	for i in 5:
		_spawn_frost_sparkle(_spawn_pos + Vector3(randf_range(-0.5, 0.5), randf_range(-0.2, 0.5), randf_range(-0.5, 0.5)), randf_range(0.35, 0.6))


func _spawn_target_lances() -> void:
	var lance_mat := ShaderMaterial.new()
	lance_mat.shader = ICE_SHADER
	lance_mat.set_shader_parameter(&"hdr_boost", 2.4)

	# If there are nearby enemies, fire visible ice lances right at them; otherwise fire 4 radial decorative lances.
	var targets: Array[Vector3] = _shard_targets.duplicate()
	if targets.is_empty():
		for i in 4:
			var a := (float(i) / 4.0) * TAU + randf_range(-0.2, 0.2)
			targets.append(_spawn_pos + Vector3(cos(a) * 2.8, randf_range(-0.2, 0.3), sin(a) * 2.8))

	for i in targets.size():
		var dst := targets[i]
		var mi := MeshInstance3D.new()
		mi.mesh = _lance_mesh_cache
		mi.material_override = lance_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mi.global_position = _spawn_pos
		var dir := (dst - _spawn_pos)
		if dir.length_squared() > 0.001:
			var up_ref := Vector3.UP if absf(dir.normalized().dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
			mi.global_basis = Basis.looking_at(dir.normalized(), up_ref)
		_lances.append({
			"node": mi,
			"start": _spawn_pos,
			"end": dst,
			"delay": float(i) * 0.02,
			"dur": 0.16,
		})


func _spawn_frost_sparkle(pos: Vector3, size: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _quad_cache
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = STAR_SHADER
	mat.set_shader_parameter(&"star_color", Color(0.651, 0.925, 1.0))
	mat.set_shader_parameter(&"core_color", Color(1.0, 1.0, 1.0))
	mat.set_shader_parameter(&"hdr_boost", 2.8)
	mi.material_override = mat
	add_child(mi)
	mi.global_position = pos
	mi.scale = Vector3.ONE * size
	_sparkles.append({
		"node": mi,
		"mat": mat,
		"size": size,
		"life": 0.28,
		"max": 0.28,
	})


func _build_light() -> void:
	_light = OmniLight3D.new()
	_light.light_color = Color(0.55, 0.88, 1.0)
	_light.light_energy = 4.2
	_light.light_specular = 0.16
	_light.omni_range = 7.0
	_light.omni_attenuation = 1.4
	_light.shadow_enabled = false
	add_child(_light)


static func _ensure_meshes() -> void:
	if _quad_cache == null:
		_quad_cache = QuadMesh.new()
		_quad_cache.size = Vector2.ONE
	if _chunk_mesh_cache == null:
		_chunk_mesh_cache = _make_crystal(0.11, 0.18, 0.14)
	if _lance_mesh_cache == null:
		# Elongated ice lance pointing along -Z (matches Basis.looking_at forward).
		var tip := Vector3(0.0, 0.0, -0.58)
		var tail := Vector3(0.0, 0.0, 0.34)
		var r := 0.10
		var ring := [
			Vector3(r, 0.0, 0.0),
			Vector3(0.0, r, 0.0),
			Vector3(-r, 0.0, 0.0),
			Vector3(0.0, -r, 0.0),
		]
		var verts := PackedVector3Array()
		var norms := PackedVector3Array()
		for i in 4:
			var a: Vector3 = ring[i]
			var b: Vector3 = ring[(i + 1) % 4]
			var nf := (b - tip).cross(a - tip).normalized()
			verts.append_array([tip, a, b])
			norms.append_array([nf, nf, nf])
			var nb := (a - tail).cross(b - tail).normalized()
			verts.append_array([tail, b, a])
			norms.append_array([nb, nb, nb])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_NORMAL] = norms
		_lance_mesh_cache = ArrayMesh.new()
		_lance_mesh_cache.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)


static func _make_crystal(r: float, top_h: float, bot_h: float) -> ArrayMesh:
	var top := Vector3(0.0, top_h, 0.0)
	var bot := Vector3(0.0, -bot_h, 0.0)
	var ring := [
		Vector3(r, 0.0, 0.0),
		Vector3(0.0, 0.0, r),
		Vector3(-r, 0.0, 0.0),
		Vector3(0.0, 0.0, -r),
	]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for i in 4:
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		var n_up := (b - top).cross(a - top).normalized()
		verts.append_array([top, a, b])
		norms.append_array([n_up, n_up, n_up])
		var n_dn := (a - bot).cross(b - bot).normalized()
		verts.append_array([bot, b, a])
		norms.append_array([n_dn, n_dn, n_dn])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh
