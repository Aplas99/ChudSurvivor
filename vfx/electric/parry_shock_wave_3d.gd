class_name ParryShockWave3D
extends Node3D

## 3D visual animation for PARRY PILLED (`parry_shock_pulse`):
## - Expanding jagged cyan-white electric shockwave ring scaled to the exact
##   pulse radius around the player.
## - Radial crackling 3D lightning arcs zapping from the player out to every
##   enemy hit by the shock pulse + bouncing plasma sparks.

const ELECTRIC_RING_SHADER: Shader = preload("res://vfx/electric/electric_ring.gdshader")

var _spawn_pos: Vector3 = Vector3.ZERO
var _radius: float = 4.8
var _targets: Array[Node3D] = []
var _elapsed: float = 0.0
var _bolt_step: int = -1

var _ring_mesh: MeshInstance3D
var _ring_mat: ShaderMaterial
var _bolts_mesh: MeshInstance3D
var _bolts_mat: ShaderMaterial
var _light: OmniLight3D
var _particles: ElectricParticles3D


static func spawn(
		parent: Node,
		origin: Vector3,
		pulse_radius: float,
		hit_targets: Array[Node3D] = []
) -> ParryShockWave3D:
	var fx := ParryShockWave3D.new()
	fx._spawn_pos = origin
	fx._radius = maxf(pulse_radius, 1.5)
	fx._targets = hit_targets
	parent.add_child(fx)
	fx.global_position = origin
	return fx


func _ready() -> void:
	global_position = _spawn_pos
	_particles = ElectricParticles3D.new()
	_particles.ground_y = _spawn_pos.y
	add_child(_particles)

	# Expanding ground electric ring matching the exact shock pulse radius.
	_ring_mesh = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(_radius * 2.0, _radius * 2.0)
	_ring_mesh.mesh = quad
	_ring_mesh.rotation.x = -PI * 0.5
	_ring_mesh.position = Vector3(0.0, 0.11, 0.0)
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = ELECTRIC_RING_SHADER
	_ring_mat.set_shader_parameter(&"hdr_boost", 2.5)
	_ring_mesh.material_override = _ring_mat
	add_child(_ring_mesh)

	# Radial lightning arcs out to hit enemies (or decorative 6-way electric arcs).
	_bolts_mesh = MeshInstance3D.new()
	_bolts_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bolts_mat = ElectricBoltMesh.make_bolt_material()
	_bolts_mesh.material_override = _bolts_mat
	add_child(_bolts_mesh)

	_light = OmniLight3D.new()
	_light.position = Vector3(0.0, 1.0, 0.0)
	_light.light_color = Color(0.45, 0.78, 1.0)
	_light.light_energy = 4.2
	_light.light_specular = 0.16
	_light.omni_range = _radius * 1.4
	_light.omni_attenuation = 1.4
	_light.shadow_enabled = false
	add_child(_light)

	for i in 18:
		var a := randf_range(0.0, TAU)
		var spd := randf_range(4.0, 9.0)
		_particles.spawn_spark(
			_spawn_pos + Vector3(0.0, 0.7, 0.0),
			Vector3(cos(a) * spd, randf_range(1.2, 3.2), sin(a) * spd),
			randf_range(0.2, 0.48),
			(i % 4) != 0
		)

	_rebuild_bolts()


func _process(delta: float) -> void:
	_elapsed += delta
	_particles.step(delta)

	if _elapsed < 0.36:
		_ring_mesh.visible = true
		_ring_mat.set_shader_parameter(&"progress", clampf(_elapsed / 0.36, 0.0, 1.0))
	else:
		_ring_mesh.visible = false

	if _elapsed < 0.32:
		var step := int(floor(_elapsed * 24.0))
		if step != _bolt_step:
			_bolt_step = step
			_rebuild_bolts()
		_bolts_mesh.visible = true
		_bolts_mat.set_shader_parameter(&"intensity", clampf(1.0 - _elapsed / 0.34, 0.0, 1.0))
		_bolts_mat.set_shader_parameter(&"afterglow", 0.0)
	elif _elapsed < 0.48:
		_bolts_mesh.visible = true
		_bolts_mat.set_shader_parameter(&"afterglow", clampf((_elapsed - 0.32) / 0.16, 0.0, 1.0))
	else:
		_bolts_mesh.visible = false

	_light.light_energy = 4.2 * exp(-_elapsed * 6.5)
	_light.visible = _light.light_energy > 0.04

	if _elapsed >= 0.60 and not _particles.has_active_particles():
		queue_free()


func _rebuild_bolts() -> void:
	var paths: Array[ElectricBoltMesh.BoltPath] = []
	var origin := Vector3(0.0, 1.0, 0.0)
	if not _targets.is_empty():
		for t in _targets:
			if not is_instance_valid(t):
				continue
			var dst := to_local(t.global_position + Vector3(0.0, 1.0, 0.0))
			paths.append_array(ElectricBoltMesh.generate_hop(origin, dst, 0.22, 0.35, 0.95))
	else:
		for i in 6:
			var a := (float(i) / 6.0) * TAU + randf_range(-0.2, 0.2)
			var dst := Vector3(cos(a) * _radius * 0.72, randf_range(0.15, 0.85), sin(a) * _radius * 0.72)
			paths.append_array(ElectricBoltMesh.generate_bolt(origin, dst, 0.26, 0.3, 0.85, 0, 1))
	_bolts_mesh.mesh = ElectricBoltMesh.build_mesh(paths, 0.068)
