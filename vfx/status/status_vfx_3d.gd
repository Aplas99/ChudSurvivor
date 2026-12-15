class_name StatusVfx3D
extends Node3D

## Per-enemy 3D status animations driven by StatusEffectComponent.
## Supports simultaneous statuses cleanly (e.g. Burning + Frozen or Burning + Shocked):
## - CHILLED / FROZEN (Sprite Fusion Ice): growing foot crystals as Chill rises,
##   snapping into a translucent jagged 3D Ice Prison encasing the enemy at 100 Chill.
## - BURNING (Sprite Fusion Fire): flickering 3D flames around the torso + rising embers.
## - SHOCKED (Sprite Fusion Lightning): rapid crackling cyan-indigo 3D arcs.

const ICE_SHADER: Shader = preload("res://vfx/ice/ice_crystal.gdshader")
const FLAME_SHADER: Shader = preload("res://vfx/fire/fire_flame.gdshader")

var chill_ratio: float = 0.0
var is_frozen: bool = false
var burn_stacks: int = 0
var shock_stacks: int = 0

var _elapsed: float = 0.0
var _was_frozen: bool = false
var _freeze_pop: float = 0.0

var _ice_root: Node3D
var _ice_spires: Array[MeshInstance3D] = []
var _ice_mat: ShaderMaterial

var _fire_root: Node3D
var _flames: Array[MeshInstance3D] = []
var _embers: Array[Dictionary] = []
var _ember_box: BoxMesh

var _shock_mesh: MeshInstance3D
var _shock_mat: ShaderMaterial
var _shock_step: int = -1

static var _spire_mesh_cache: ArrayMesh
static var _flame_quad_cache: QuadMesh


func _ready() -> void:
	_ensure_meshes()
	_build_ice_prison()
	_build_burn_flames()
	_build_shock_arcs()


func sync_state(chill_frac: float, frozen: bool, burns: int, shocks: int) -> void:
	chill_ratio = clampf(chill_frac, 0.0, 1.0)
	if frozen and not _was_frozen:
		_freeze_pop = 0.001
	_was_frozen = frozen
	is_frozen = frozen
	burn_stacks = maxi(burns, 0)
	shock_stacks = maxi(shocks, 0)


func clear_all() -> void:
	chill_ratio = 0.0
	is_frozen = false
	_was_frozen = false
	burn_stacks = 0
	shock_stacks = 0
	if _ice_root:
		_ice_root.visible = false
	if _fire_root:
		_fire_root.visible = false
	if _shock_mesh:
		_shock_mesh.visible = false


func _process(delta: float) -> void:
	_elapsed += delta
	_tick_ice(delta)
	_tick_fire(delta)
	_tick_shock()


func _tick_ice(delta: float) -> void:
	if _ice_root == null:
		return
	if is_frozen:
		_ice_root.visible = true
		_freeze_pop = minf(_freeze_pop + delta / 0.14, 1.0)
		var pop_scale := _out_back(_freeze_pop, 1.9)
		_ice_root.scale = Vector3(pop_scale, pop_scale, pop_scale)
		_ice_mat.set_shader_parameter(&"opacity", 0.78)
		_ice_mat.set_shader_parameter(&"hdr_boost", 1.75)
	elif chill_ratio > 0.1:
		_ice_root.visible = true
		# Frost spikes grow steadily around the enemy's feet as Chill builds toward 100.
		var grow := lerpf(0.24, 0.58, chill_ratio)
		_ice_root.scale = Vector3(0.85, grow, 0.85)
		_ice_mat.set_shader_parameter(&"opacity", 0.58)
		_ice_mat.set_shader_parameter(&"hdr_boost", 1.45)
	else:
		_ice_root.visible = false


func _tick_fire(delta: float) -> void:
	if _fire_root == null:
		return
	var burning := burn_stacks > 0
	_fire_root.visible = burning or not _embers.is_empty()

	if burning:
		var stack_scale := clampf(0.85 + float(burn_stacks) * 0.16, 0.85, 1.55)
		for i in _flames.size():
			var f := _flames[i]
			f.visible = true
			var a := (float(i) / float(_flames.size())) * TAU + _elapsed * 1.4
			var r := 0.34
			var pulse := 0.88 + 0.18 * sin(_elapsed * 9.5 + float(i) * 2.1)
			f.position = Vector3(cos(a) * r, 0.72 + float(i % 2) * 0.28, sin(a) * r)
			f.scale = Vector3(0.46 * stack_scale * pulse, 0.68 * stack_scale * pulse, 0.46)
		if randf() < delta * (7.0 + float(burn_stacks) * 2.5) and _embers.size() < 8:
			_spawn_ember()
	else:
		for f in _flames:
			f.visible = false

	for i in range(_embers.size() - 1, -1, -1):
		var e: Dictionary = _embers[i]
		var life := float(e["life"]) - delta
		var mi := e["node"] as MeshInstance3D
		if life <= 0.0 or not is_instance_valid(mi):
			if is_instance_valid(mi):
				mi.queue_free()
			_embers.remove_at(i)
			continue
		e["life"] = life
		var vel := e["vel"] as Vector3
		mi.position += vel * delta
		var k := clampf(life / float(e["max"]), 0.0, 1.0)
		var mat := e["mat"] as StandardMaterial3D
		mat.albedo_color = Color(lerpf(2.4, 3.4, k), lerpf(0.55, 2.0, k), 0.2, k)
		mi.scale = Vector3.ONE * (0.45 + 0.65 * k)


func _tick_shock() -> void:
	if _shock_mesh == null:
		return
	if shock_stacks <= 0:
		_shock_mesh.visible = false
		return

	_shock_mesh.visible = true
	var step := int(floor(_elapsed * 15.0))
	if step != _shock_step:
		_shock_step = step
		var paths: Array[ElectricBoltMesh.BoltPath] = []
		var arc_count := mini(2 + shock_stacks, 4)
		for i in arc_count:
			var a0 := randf_range(0.0, TAU)
			var h0 := randf_range(0.28, 1.55)
			var r0 := randf_range(0.32, 0.50)
			var p0 := Vector3(cos(a0) * r0, h0, sin(a0) * r0)
			var a1 := a0 + randf_range(-1.4, 1.4)
			var p1 := Vector3(cos(a1) * r0, clampf(h0 + randf_range(-0.55, 0.55), 0.12, 1.75), sin(a1) * r0)
			paths.append_array(ElectricBoltMesh.generate_bolt(p0, p1, 0.40, 0.25, 0.82, 0, 1))
		_shock_mesh.mesh = ElectricBoltMesh.build_mesh(paths, 0.036)

	var flick := 0.65 + 0.35 * sin(_elapsed * 52.0)
	_shock_mat.set_shader_parameter(&"intensity", flick)


func _spawn_ember() -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _ember_box
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(3.2, 1.6, 0.3, 1.0)
	mi.material_override = mat
	var a := randf_range(0.0, TAU)
	mi.position = Vector3(cos(a) * 0.34, randf_range(0.5, 1.25), sin(a) * 0.34)
	_fire_root.add_child(mi)
	_embers.append({
		"node": mi,
		"mat": mat,
		"vel": Vector3(randf_range(-0.45, 0.45), randf_range(1.2, 2.4), randf_range(-0.45, 0.45)),
		"life": randf_range(0.35, 0.68),
		"max": 0.68,
	})


func _build_ice_prison() -> void:
	_ice_root = Node3D.new()
	_ice_root.visible = false
	add_child(_ice_root)

	_ice_mat = ShaderMaterial.new()
	_ice_mat.shader = ICE_SHADER
	_ice_mat.set_shader_parameter(&"opacity", 0.78)

	# 5 asymmetrical jagged ice crystal spires matching Sprite Fusion's `freeze()` layout.
	var specs: Array[Array] = [
		[Vector3(0.0, 0.0, 0.0), Vector3(0.52, 1.75, 0.52), Vector3(0.06, 0.2, -0.05)],
		[Vector3(0.28, 0.0, 0.16), Vector3(0.34, 1.25, 0.34), Vector3(0.22, 0.8, -0.25)],
		[Vector3(-0.30, 0.0, 0.14), Vector3(0.36, 1.32, 0.36), Vector3(-0.20, 2.1, 0.26)],
		[Vector3(0.14, 0.0, -0.28), Vector3(0.32, 1.15, 0.32), Vector3(-0.24, 3.6, -0.18)],
		[Vector3(-0.18, 0.0, -0.24), Vector3(0.30, 1.05, 0.30), Vector3(0.18, 4.9, 0.24)],
	]
	for sp in specs:
		var mi := MeshInstance3D.new()
		mi.mesh = _spire_mesh_cache
		mi.material_override = _ice_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = sp[0]
		mi.scale = sp[1]
		mi.rotation = sp[2]
		_ice_root.add_child(mi)
		_ice_spires.append(mi)


func _build_burn_flames() -> void:
	_fire_root = Node3D.new()
	_fire_root.visible = false
	add_child(_fire_root)

	for i in 3:
		var fm := MeshInstance3D.new()
		fm.mesh = _flame_quad_cache
		fm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := ShaderMaterial.new()
		mat.shader = FLAME_SHADER
		mat.set_shader_parameter(&"seed", float(i) * 2.17 + randf())
		mat.set_shader_parameter(&"speed", randf_range(6.2, 8.2))
		fm.material_override = mat
		_fire_root.add_child(fm)
		_flames.append(fm)

	_ember_box = BoxMesh.new()
	_ember_box.size = Vector3(0.05, 0.08, 0.05)


func _build_shock_arcs() -> void:
	_shock_mesh = MeshInstance3D.new()
	_shock_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shock_mesh.visible = false
	_shock_mat = ElectricBoltMesh.make_bolt_material()
	_shock_mesh.material_override = _shock_mat
	add_child(_shock_mesh)


static func _out_back(t: float, s: float = 1.7) -> float:
	var u := clampf(t, 0.0, 1.0) - 1.0
	return 1.0 + (s + 1.0) * u * u * u + s * u * u


static func _ensure_meshes() -> void:
	if _flame_quad_cache == null:
		_flame_quad_cache = QuadMesh.new()
		_flame_quad_cache.size = Vector2.ONE
	if _spire_mesh_cache == null:
		# 5-sided pointed crystal prism (y=0 base to y=1 tip, clockwise outward faces).
		var sides := 5
		var base_r := 0.82
		var mid_r := 0.92
		var mid_y := 0.58
		var tip := Vector3(0.0, 1.0, 0.0)
		var base_ring: Array[Vector3] = []
		var mid_ring: Array[Vector3] = []
		for i in sides:
			var a := (float(i) / float(sides)) * TAU
			base_ring.append(Vector3(cos(a) * base_r, 0.0, sin(a) * base_r))
			mid_ring.append(Vector3(cos(a) * mid_r, mid_y, sin(a) * mid_r))

		var verts := PackedVector3Array()
		var norms := PackedVector3Array()
		for i in sides:
			var b0 := base_ring[i]
			var b1 := base_ring[(i + 1) % sides]
			var m0 := mid_ring[i]
			var m1 := mid_ring[(i + 1) % sides]
			# Lower wall quad (2 triangles, clockwise from outside).
			var nw := (b1 - b0).cross(m0 - b0).normalized()
			verts.append_array([b0, b1, m1, b0, m1, m0])
			norms.append_array([nw, nw, nw, nw, nw, nw])
			# Upper pyramid tip facet (clockwise from outside).
			var nt := (m1 - tip).cross(m0 - tip).normalized()
			verts.append_array([tip, m0, m1])
			norms.append_array([nt, nt, nt])

		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_NORMAL] = norms
		_spire_mesh_cache = ArrayMesh.new()
		_spire_mesh_cache.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
