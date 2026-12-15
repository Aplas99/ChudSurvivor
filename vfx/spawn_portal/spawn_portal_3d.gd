class_name SpawnPortal3D
extends Node3D

## Ground summoning circle + rising energy column telegraph played before an
## enemy emerges at a dynamic spawn point.

signal ready_to_spawn

@export var telegraph_duration: float = 0.85
@export var portal_color: Color = Color(0.55, 2.6, 0.95, 1.0)
@export var radius: float = 0.95

var _age: float = 0.0
var _emitted: bool = false
var _outer_ring: MeshInstance3D
var _inner_ring: MeshInstance3D
var _pillar: MeshInstance3D
var _outer_mat: StandardMaterial3D
var _inner_mat: StandardMaterial3D
var _pillar_mat: StandardMaterial3D
var _particles: CPUParticles3D


static func spawn(
		parent: Node,
		at: Vector3,
		color: Color = Color(0.55, 2.6, 0.95, 1.0),
		duration: float = 0.85,
		portal_radius: float = 0.95
) -> SpawnPortal3D:
	var portal := SpawnPortal3D.new()
	portal.portal_color = color
	portal.telegraph_duration = duration
	portal.radius = portal_radius
	parent.add_child(portal)
	portal.global_position = at + Vector3(0.0, 0.04, 0.0)
	AudioManager.play_sfx_at(portal, &"portal_open", portal.global_position)
	return portal


func _ready() -> void:
	_outer_ring = _make_ring(0.86, 1.0, portal_color)
	_outer_mat = _outer_ring.material_override as StandardMaterial3D
	add_child(_outer_ring)

	_inner_ring = _make_ring(0.45, 0.56, Color(portal_color.r * 1.2, portal_color.g * 1.2, portal_color.b * 1.2, 1.0))
	_inner_mat = _inner_ring.material_override as StandardMaterial3D
	add_child(_inner_ring)

	_pillar = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.28
	cyl.bottom_radius = 0.62
	cyl.height = 2.1
	cyl.radial_segments = 16
	_pillar.mesh = cyl
	_pillar.position = Vector3(0.0, 1.05, 0.0)
	_pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pillar_mat = _make_mat(Color(portal_color.r, portal_color.g, portal_color.b, 0.25))
	_pillar.material_override = _pillar_mat
	add_child(_pillar)

	_particles = _make_rising_particles()
	add_child(_particles)
	_particles.emitting = true


func _process(delta: float) -> void:
	_age += delta
	var total := telegraph_duration + 0.35

	if not _emitted and _age >= telegraph_duration:
		_emitted = true
		ready_to_spawn.emit()

	if _age >= total:
		queue_free()
		return

	if _age < telegraph_duration:
		var t := clampf(_age / maxf(telegraph_duration, 0.05), 0.0, 1.0)
		var open_s := ease(t, 0.35) * radius
		_outer_ring.scale = Vector3(open_s, 1.0, open_s)
		_inner_ring.scale = Vector3(open_s * (0.75 + 0.25 * sin(t * PI)), 1.0, open_s * (0.75 + 0.25 * sin(t * PI)))
		_outer_ring.rotate_y(delta * 2.2)
		_inner_ring.rotate_y(-delta * 3.8)
		_outer_mat.albedo_color.a = clampf(t * 1.4, 0.0, 0.95)
		_inner_mat.albedo_color.a = clampf(t * 1.6, 0.0, 1.0)
		_pillar.scale = Vector3(open_s, clampf(t * 1.2, 0.1, 1.0), open_s)
		_pillar_mat.albedo_color.a = 0.18 + 0.22 * t
	else:
		var fade_t := clampf((_age - telegraph_duration) / 0.35, 0.0, 1.0)
		var fade := 1.0 - fade_t
		var burst_s := radius * lerpf(1.0, 1.45, fade_t)
		_outer_ring.scale = Vector3(burst_s, 1.0, burst_s)
		_inner_ring.scale = Vector3(radius * fade, 1.0, radius * fade)
		_outer_mat.albedo_color.a = fade
		_inner_mat.albedo_color.a = fade
		_pillar.scale = Vector3(radius * fade, 1.0 + fade_t * 0.6, radius * fade)
		_pillar_mat.albedo_color.a = 0.35 * fade


func _make_ring(inner_r: float, outer_r: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = inner_r
	torus.outer_radius = outer_r
	torus.rings = 32
	torus.ring_segments = 8
	mi.mesh = torus
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.material_override = _make_mat(color)
	return mi


func _make_rising_particles() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 14
	p.lifetime = 0.55
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_radius = radius * 0.75
	p.emission_ring_inner_radius = radius * 0.2
	p.emission_ring_height = 0.05
	p.direction = Vector3.UP
	p.spread = 12.0
	p.initial_velocity_min = 1.6
	p.initial_velocity_max = 3.2
	p.gravity = Vector3.ZERO
	var m := BoxMesh.new()
	m.size = Vector3(0.05, 0.16, 0.05)
	m.material = _make_mat(portal_color)
	p.mesh = m
	return p


func _make_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = color
	return mat
