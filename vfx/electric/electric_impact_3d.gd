class_name ElectricImpact3D
extends Node3D

## On-hit 3D electric impact, target shock crackle, and visual chain arcs,
## combining Sprite Fusion's `impact()`, `crackle()`, and `arc()`/`hop()`.
## - Immediate HDR flash orb + expanding Bayer-dithered cyan/cobalt shockwave ring
##   + 7-bolt electric star burst + bouncing plasma & amber sparks.
## - Brief electrified crackle wrapping the hit target's silhouette (~0.65s).
## - Visual arched chain-lightning `hop()` arcs leaping to nearby enemies.

const RING_SHADER: Shader = preload("res://vfx/electric/electric_ring.gdshader")

const CORE_COLOR := Color(4.0, 4.3, 4.8, 1.0)
const MID_COLOR := Color(1.4, 2.6, 3.8, 1.0)

var target_node: Node3D
var chain_targets: Array[Node3D] = []
var owner_time: TimeScaleComponent
var size: float = 1.25
var shock_duration: float = 0.65
var chain_duration: float = 0.36
var _spawn_pos: Vector3 = Vector3.ZERO

var _elapsed: float = 0.0
var _star_step: int = -1
var _crackle_step: int = -1
var _chain_step: int = -1
var _core_mesh: MeshInstance3D
var _core_mat: StandardMaterial3D
var _ring_mesh: MeshInstance3D
var _ring_mat: ShaderMaterial
var _star_mesh: MeshInstance3D
var _star_mat: ShaderMaterial
var _crackle_mesh: MeshInstance3D
var _crackle_mat: ShaderMaterial
var _chain_mesh: MeshInstance3D
var _chain_mat: ShaderMaterial
var _light: OmniLight3D
var _particles: ElectricParticles3D


static func spawn(
		parent: Node,
		contact_pos: Vector3,
		hit_target: Node3D,
		nearby_chain_targets: Array[Node3D] = [],
		impact_size: float = 1.25,
		time_comp: TimeScaleComponent = null
) -> ElectricImpact3D:
	var fx := ElectricImpact3D.new()
	fx.target_node = hit_target
	fx.chain_targets = nearby_chain_targets
	fx.size = impact_size
	fx.owner_time = time_comp
	fx._spawn_pos = contact_pos
	parent.add_child(fx)
	fx.global_position = contact_pos
	return fx


func _ready() -> void:
	global_position = _spawn_pos
	_particles = ElectricParticles3D.new()
	_particles.ground_y = target_node.global_position.y if is_instance_valid(target_node) else maxf(global_position.y - 1.0, 0.0)
	add_child(_particles)

	# Core HDR impact flash orb.
	_core_mesh = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.18 * size
	sphere.height = 0.36 * size
	sphere.radial_segments = 12
	sphere.rings = 6
	_core_mesh.mesh = sphere
	_core_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_core_mat = StandardMaterial3D.new()
	_core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_core_mat.no_depth_test = true
	_core_mat.albedo_color = CORE_COLOR
	_core_mesh.material_override = _core_mat
	add_child(_core_mesh)

	# Expanding camera-aligned electric shockwave ring (oriented vertically/horizontally).
	_ring_mesh = MeshInstance3D.new()
	var quad := QuadMesh.new()
	var r := 1.65 * size
	quad.size = Vector2(r, r)
	_ring_mesh.mesh = quad
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = RING_SHADER
	_ring_mesh.material_override = _ring_mat
	add_child(_ring_mesh)

	# 7-bolt electric star burst.
	_star_mesh = MeshInstance3D.new()
	_star_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_star_mat = ElectricBoltMesh.make_bolt_material()
	_star_mesh.material_override = _star_mat
	add_child(_star_mesh)

	# Electrified crackle wrapping hit target.
	_crackle_mesh = MeshInstance3D.new()
	_crackle_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_crackle_mat = ElectricBoltMesh.make_bolt_material()
	_crackle_mesh.material_override = _crackle_mat
	add_child(_crackle_mesh)

	# Visual chain lightning hop arcs to nearby enemies.
	_chain_mesh = MeshInstance3D.new()
	_chain_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chain_mat = ElectricBoltMesh.make_bolt_material()
	_chain_mesh.material_override = _chain_mat
	add_child(_chain_mesh)

	_light = OmniLight3D.new()
	_light.light_color = Color(0.48, 0.78, 1.0)
	_light.light_energy = 3.0 * size
	_light.light_specular = 0.18
	_light.omni_range = 5.5
	_light.omni_attenuation = 1.5
	_light.shadow_enabled = false
	add_child(_light)

	# Immediate plasma + hot amber spark burst.
	var spark_n := maxi(int(round(22 * size)), 14)
	for i in spark_n:
		var a := randf_range(0.0, TAU)
		var elev := randf_range(-0.3, 1.1)
		var spd := randf_range(2.8, 7.6) * sqrt(size)
		var vel := Vector3(cos(a) * cos(elev) * spd, sin(elev) * spd + 1.2, sin(a) * cos(elev) * spd)
		_particles.spawn_spark(global_position, vel, randf_range(0.18, 0.55), (i % 4) != 0)

	# Initial smoke puff at impact.
	for i in 2:
		_particles.spawn_smoke(
			global_position + Vector3(randf_range(-0.2, 0.2), 0.0, randf_range(-0.2, 0.2)),
			Vector3(randf_range(-0.4, 0.4), randf_range(0.4, 1.0), randf_range(-0.4, 0.4)),
			randf_range(0.65, 1.1),
			0.24 * size
		)

	_rebuild_star()
	_rebuild_crackle()
	_rebuild_chain()


func _process(delta: float) -> void:
	var dt := delta
	if is_instance_valid(owner_time):
		dt *= owner_time.scale
	_elapsed += dt
	_particles.step(dt)

	# Billboard the shockwave ring toward the active 3D camera so it reads like a crisp impact halo.
	var cam := get_viewport().get_camera_3d()
	if cam and _ring_mesh.visible:
		_ring_mesh.global_basis = cam.global_basis

	# Core flash (0..0.09s).
	if _elapsed < 0.09:
		var t := _elapsed / 0.09
		_core_mesh.visible = true
		_core_mesh.scale = Vector3.ONE * lerpf(1.25, 0.15, t)
		_core_mat.albedo_color = CORE_COLOR.lerp(MID_COLOR, t)
		_core_mat.albedo_color.a = 1.0 - t * t
	else:
		_core_mesh.visible = false

	# Shockwave ring (0..0.30s).
	if _elapsed < 0.30:
		_ring_mesh.visible = true
		_ring_mat.set_shader_parameter(&"progress", clampf(_elapsed / 0.30, 0.0, 1.0))
	else:
		_ring_mesh.visible = false

	# 7-bolt star burst (0..0.26s, refreshed at 30 Hz).
	if _elapsed < 0.26:
		var s_step := int(floor(_elapsed * 30.0))
		if s_step != _star_step:
			_star_step = s_step
			_rebuild_star()
		_star_mesh.visible = true
		_star_mat.set_shader_parameter(&"intensity", clampf(1.0 - _elapsed / 0.30, 0.0, 1.0))
	else:
		_star_mesh.visible = false

	# Electrified crackle on hit target (0..shock_duration, refreshed at 16 Hz).
	if _elapsed < shock_duration and is_instance_valid(target_node):
		var c_step := int(floor(_elapsed * 16.0))
		if c_step != _crackle_step:
			_crackle_step = c_step
			_rebuild_crackle()
		var fade := clampf(1.0 - maxf(_elapsed - (shock_duration - 0.2), 0.0) / 0.2, 0.0, 1.0)
		_crackle_mesh.visible = true
		_crackle_mat.set_shader_parameter(&"intensity", (0.7 + 0.3 * sin(_elapsed * 55.0)) * fade)
	else:
		_crackle_mesh.visible = false

	# Visual chain lightning hop arcs (0..chain_duration, refreshed at 24 Hz).
	if not chain_targets.is_empty() and _elapsed < chain_duration + 0.18:
		if _elapsed < chain_duration:
			var ch_step := int(floor(_elapsed * 24.0))
			if ch_step != _chain_step:
				_chain_step = ch_step
				_rebuild_chain()
			var flick := 0.8 + 0.2 * sin(_elapsed * 61.0) * sin(_elapsed * 23.0)
			_chain_mesh.visible = true
			_chain_mat.set_shader_parameter(&"intensity", flick)
			_chain_mat.set_shader_parameter(&"afterglow", 0.0)
		else:
			var after_t := clampf((_elapsed - chain_duration) / 0.18, 0.0, 1.0)
			_chain_mesh.visible = true
			_chain_mat.set_shader_parameter(&"afterglow", after_t)
	else:
		_chain_mesh.visible = false

	# Pulsing OmniLight3D.
	var strobe := 0.75 + 0.25 * sin(_elapsed * 65.0)
	_light.light_energy = 4.2 * size * exp(-_elapsed * 5.2) * strobe
	_light.visible = _light.light_energy > 0.05

	var max_life := maxf(shock_duration, chain_duration + 0.2) + 0.1
	if _elapsed >= max_life and not _particles.has_active_particles():
		queue_free()


func _rebuild_star() -> void:
	var all_paths: Array[ElectricBoltMesh.BoltPath] = []
	var len_k := maxf(0.2, 1.0 - _elapsed / 0.30)
	for i in 7:
		var a := (float(i) / 7.0) * TAU + randf_range(-0.2, 0.2)
		var elev := randf_range(-0.7, 0.85)
		var r := randf_range(0.55, 1.15) * size * len_k
		var tip := Vector3(cos(a) * cos(elev) * r, sin(elev) * r, sin(a) * cos(elev) * r)
		all_paths.append_array(ElectricBoltMesh.generate_bolt(Vector3.ZERO, tip, 0.30, 0.35, 0.9, 0, 1))
	_star_mesh.mesh = ElectricBoltMesh.build_mesh(all_paths, 0.052 * size)


func _rebuild_crackle() -> void:
	if not is_instance_valid(target_node):
		return
	var center := to_local(target_node.global_position + Vector3(0.0, 0.95, 0.0))
	var all_paths: Array[ElectricBoltMesh.BoltPath] = []
	for i in 3:
		var a := randf_range(0.0, TAU)
		var h0 := randf_range(-0.6, 0.65)
		var r := randf_range(0.30, 0.52)
		var p0 := center + Vector3(cos(a) * r, h0, sin(a) * r)
		var a2 := a + randf_range(-1.3, 1.3)
		var p1 := center + Vector3(cos(a2) * r, clampf(h0 + randf_range(-0.5, 0.5), -0.8, 0.8), sin(a2) * r)
		all_paths.append_array(ElectricBoltMesh.generate_bolt(p0, p1, 0.42, 0.28, 0.82, 0, 1))

	if randf() < 0.45:
		var spark_pos := target_node.global_position + Vector3(randf_range(-0.35, 0.35), randf_range(0.4, 1.4), randf_range(-0.35, 0.35))
		_particles.spawn_spark(
			spark_pos,
			Vector3(randf_range(-2.4, 2.4), randf_range(0.4, 2.6), randf_range(-2.4, 2.4)),
			randf_range(0.12, 0.26),
			true
		)
	_crackle_mesh.mesh = ElectricBoltMesh.build_mesh(all_paths, 0.04)


func _rebuild_chain() -> void:
	if chain_targets.is_empty():
		return
	var all_paths: Array[ElectricBoltMesh.BoltPath] = []
	var prev_world := target_node.global_position + Vector3(0.0, 1.0, 0.0) if is_instance_valid(target_node) else global_position
	for nxt in chain_targets:
		if not is_instance_valid(nxt):
			continue
		var nxt_world := nxt.global_position + Vector3(0.0, 1.0, 0.0)
		var p0 := to_local(prev_world)
		var p1 := to_local(nxt_world)
		all_paths.append_array(ElectricBoltMesh.generate_hop(p0, p1, 0.22, 0.38, 0.95))
		prev_world = nxt_world
	_chain_mesh.mesh = ElectricBoltMesh.build_mesh(all_paths, 0.068)
