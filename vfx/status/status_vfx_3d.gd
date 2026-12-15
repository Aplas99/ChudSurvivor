class_name StatusVfx3D
extends Node3D

## Per-enemy stylized 3D status VFX (LoL readability style):
## - CHILLED / FROZEN (Image 1): Applies `frozen_coat.gdshader` directly onto
##   the enemy's own 3D body meshes via `material_overlay`, creeping up from
##   the feet as Chill builds (0..99) and encasing the whole body in glistening
##   crystalline ice at 100 Chill, with soft GPUParticles3D cold frost mist.
## - BURNING: Clean, restrained flickering flames + rising ember sparks.
## - SHOCKED: High-frequency crackling cyan-indigo 3D lightning arcs.

const FROZEN_COAT_SHADER: Shader = preload("res://vfx/ice/frozen_coat.gdshader")
const FLAME_SHADER: Shader = preload("res://vfx/fire/fire_flame.gdshader")

var chill_ratio: float = 0.0
var is_frozen: bool = false
var burn_stacks: int = 0
var shock_stacks: int = 0

var _elapsed: float = 0.0
var _display_freeze: float = 0.0
var _target_meshes: Array[MeshInstance3D] = []

var _frozen_mat: ShaderMaterial
var _coat_applied: bool = false
var _frost_mist: GPUParticles3D

var _fire_root: Node3D
var _flames: Array[MeshInstance3D] = []
var _embers: Array[Dictionary] = []
var _ember_box: BoxMesh

var _shock_mesh: MeshInstance3D
var _shock_mat: ShaderMaterial
var _shock_step: int = -1

static var _flame_quad_cache: QuadMesh
static var _mist_quad_cache: QuadMesh


func _ready() -> void:
	_ensure_meshes()
	_cache_owner_meshes()
	_build_frozen_coat_and_mist()
	_build_burn_flames()
	_build_shock_arcs()


func _exit_tree() -> void:
	_set_frozen_coat(false)


func sync_state(chill_frac: float, frozen: bool, burns: int, shocks: int) -> void:
	chill_ratio = clampf(chill_frac, 0.0, 1.0)
	is_frozen = frozen
	burn_stacks = maxi(burns, 0)
	shock_stacks = maxi(shocks, 0)


func clear_all() -> void:
	chill_ratio = 0.0
	is_frozen = false
	_display_freeze = 0.0
	burn_stacks = 0
	shock_stacks = 0
	_set_frozen_coat(false)
	if _frost_mist:
		_frost_mist.emitting = false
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
	var target_freeze := 1.0 if is_frozen else (lerpf(0.18, 0.72, chill_ratio) if chill_ratio > 0.1 else 0.0)
	var rate := 8.5 if target_freeze > _display_freeze else 5.0
	_display_freeze = move_toward(_display_freeze, target_freeze, delta * rate)

	var show_ice := _display_freeze > 0.02
	if show_ice:
		if _target_meshes.is_empty():
			_cache_owner_meshes()
		var parent_3d := get_parent() as Node3D
		var base_y := parent_3d.global_position.y if parent_3d else global_position.y
		_frozen_mat.set_shader_parameter(&"freeze_amount", _display_freeze)
		_frozen_mat.set_shader_parameter(&"actor_base_y", base_y)
		_set_frozen_coat(true)
	else:
		_set_frozen_coat(false)

	if _frost_mist:
		_frost_mist.emitting = is_frozen or chill_ratio > 0.45


func _set_frozen_coat(enabled: bool) -> void:
	if not enabled:
		if not _coat_applied:
			return
		_coat_applied = false
		for mi in _target_meshes:
			if is_instance_valid(mi) and mi.material_overlay == _frozen_mat:
				mi.material_overlay = null
		return

	_coat_applied = true
	for mi in _target_meshes:
		if not is_instance_valid(mi):
			continue
		# Preserve active white HitFlash overlays; re-apply once hit flash clears.
		if mi.material_overlay == null:
			mi.material_overlay = _frozen_mat


func _tick_fire(delta: float) -> void:
	if _fire_root == null:
		return
	var burning := burn_stacks > 0
	_fire_root.visible = burning or not _embers.is_empty()

	if burning:
		var stack_scale := clampf(0.75 + float(burn_stacks) * 0.12, 0.75, 1.25)
		for i in _flames.size():
			var f := _flames[i]
			f.visible = true
			var a := (float(i) / float(_flames.size())) * TAU + _elapsed * 1.5
			var r := 0.30
			var pulse := 0.88 + 0.16 * sin(_elapsed * 9.5 + float(i) * 2.1)
			f.position = Vector3(cos(a) * r, 0.75 + float(i % 2) * 0.25, sin(a) * r)
			f.scale = Vector3(0.36 * stack_scale * pulse, 0.52 * stack_scale * pulse, 0.36)
		if randf() < delta * (4.5 + float(burn_stacks) * 1.5) and _embers.size() < 6:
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
		mi.position += (e["vel"] as Vector3) * delta
		var k := clampf(life / float(e["max"]), 0.0, 1.0)
		var mat := e["mat"] as StandardMaterial3D
		mat.albedo_color = Color(lerpf(2.0, 2.8, k), lerpf(0.45, 1.6, k), 0.18, k)
		mi.scale = Vector3.ONE * (0.4 + 0.55 * k)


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
			var r0 := randf_range(0.32, 0.48)
			var p0 := Vector3(cos(a0) * r0, h0, sin(a0) * r0)
			var a1 := a0 + randf_range(-1.4, 1.4)
			var p1 := Vector3(cos(a1) * r0, clampf(h0 + randf_range(-0.55, 0.55), 0.12, 1.75), sin(a1) * r0)
			paths.append_array(ElectricBoltMesh.generate_bolt(p0, p1, 0.40, 0.25, 0.82, 0, 1))
		_shock_mesh.mesh = ElectricBoltMesh.build_mesh(paths, 0.032)

	var flick := 0.65 + 0.35 * sin(_elapsed * 52.0)
	_shock_mat.set_shader_parameter(&"intensity", flick)


func _spawn_ember() -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _ember_box
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(2.6, 1.3, 0.25, 1.0)
	mi.material_override = mat
	var a := randf_range(0.0, TAU)
	mi.position = Vector3(cos(a) * 0.30, randf_range(0.55, 1.25), sin(a) * 0.30)
	_fire_root.add_child(mi)
	_embers.append({
		"node": mi,
		"mat": mat,
		"vel": Vector3(randf_range(-0.35, 0.35), randf_range(1.0, 2.0), randf_range(-0.35, 0.35)),
		"life": randf_range(0.32, 0.60),
		"max": 0.60,
	})


func _cache_owner_meshes() -> void:
	_target_meshes.clear()
	var actor := get_parent()
	if actor == null:
		return
	var search_root: Node = actor.get_node_or_null(^"ModelPivot")
	if search_root == null:
		search_root = actor
	for child in search_root.find_children("*", "MeshInstance3D", true, false):
		if child is SlashEffect or child.is_ancestor_of(self) or self.is_ancestor_of(child):
			continue
		_target_meshes.append(child as MeshInstance3D)


func _build_frozen_coat_and_mist() -> void:
	_frozen_mat = ShaderMaterial.new()
	_frozen_mat.shader = FROZEN_COAT_SHADER
	_frozen_mat.set_shader_parameter(&"freeze_amount", 0.0)

	# Lightweight GPUParticles3D cold frost vapor & tiny ice flecks drifting off the body (Image 1).
	_frost_mist = GPUParticles3D.new()
	_frost_mist.amount = 18
	_frost_mist.lifetime = 1.15
	_frost_mist.emitting = false
	_frost_mist.position = Vector3(0.0, 0.95, 0.0)
	_frost_mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var proc := ParticleProcessMaterial.new()
	proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	proc.emission_box_extents = Vector3(0.32, 0.65, 0.32)
	proc.direction = Vector3(-0.3, 0.4, 0.0)
	proc.spread = 45.0
	proc.initial_velocity_min = 0.25
	proc.initial_velocity_max = 0.65
	proc.gravity = Vector3(0.0, -0.35, 0.0)
	proc.damping_min = 0.6
	proc.damping_max = 1.2
	proc.scale_min = 0.25
	proc.scale_max = 0.65

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.25, 0.75, 1.0])
	grad.colors = PackedColorArray([
		Color(0.85, 0.96, 1.0, 0.0),
		Color(0.75, 0.92, 1.0, 0.42),
		Color(0.45, 0.76, 0.98, 0.22),
		Color(0.35, 0.65, 0.95, 0.0),
	])
	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = grad
	proc.color_ramp = grad_tex
	_frost_mist.process_material = proc

	var mist_mat := StandardMaterial3D.new()
	mist_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mist_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mist_mat.vertex_color_use_as_albedo = true
	mist_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mist_mat.billboard_keep_scale = true
	mist_mat.albedo_texture = _make_soft_radial_texture()
	_mist_quad_cache.material = mist_mat
	_frost_mist.draw_pass_1 = _mist_quad_cache
	add_child(_frost_mist)


func _build_burn_flames() -> void:
	_fire_root = Node3D.new()
	_fire_root.visible = false
	add_child(_fire_root)

	for i in 2:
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
	_ember_box.size = Vector3(0.045, 0.075, 0.045)


func _build_shock_arcs() -> void:
	_shock_mesh = MeshInstance3D.new()
	_shock_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shock_mesh.visible = false
	_shock_mat = ElectricBoltMesh.make_bolt_material()
	_shock_mesh.material_override = _shock_mat
	add_child(_shock_mesh)


static func _make_soft_radial_texture() -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)])
	tex.gradient = g
	return tex


static func _ensure_meshes() -> void:
	if _flame_quad_cache == null:
		_flame_quad_cache = QuadMesh.new()
		_flame_quad_cache.size = Vector2.ONE
	if _mist_quad_cache == null:
		_mist_quad_cache = QuadMesh.new()
		_mist_quad_cache.size = Vector2(0.55, 0.55)
