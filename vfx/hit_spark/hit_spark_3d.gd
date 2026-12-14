class_name HitSpark3D
extends Node3D

## Native 3D impact effect at a hit's contact point: bright HDR core flash,
## expanding impact ring (for heavy hits/parries), fast streak sparks, and dark
## impact shards. Built entirely in code with zero texture dependencies.

const BURST_TIME := 0.16
const FREE_AFTER := 0.75
const HEAVY_SIZE := 1.3

const BURST_COLOR := Color(3.2, 2.3, 1.1)
const BURST_COLOR_HEAVY := Color(3.6, 1.5, 0.8)
const CORE_COLOR := Color(4.0, 4.0, 3.6)
const SPARK_COLOR := Color(3.0, 2.0, 0.9)
const SHARD_COLOR := Color(0.08, 0.04, 0.06)

var _direction: Vector3 = Vector3.BACK
var _size: float = 1.0
var _tint: Color = Color(0.0, 0.0, 0.0, 0.0)
var _age: float = 0.0

var _core_mesh: MeshInstance3D
var _core_mat: StandardMaterial3D
var _ring_mesh: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _streak_mesh: MeshInstance3D
var _streak_mat: StandardMaterial3D


static func spawn(
		parent: Node,
		at: Vector3,
		direction: Vector3,
		size: float = 1.0,
		tint: Color = Color(0.0, 0.0, 0.0, 0.0)
) -> HitSpark3D:
	var spark := HitSpark3D.new()
	spark._direction = direction.normalized() if direction.length_squared() > 0.001 else Vector3.BACK
	spark._size = size
	spark._tint = tint
	parent.add_child(spark)
	spark.global_position = at
	return spark


func _ready() -> void:
	var primary := _tint if _tint.a > 0.0 else (BURST_COLOR_HEAVY if _size >= HEAVY_SIZE else BURST_COLOR)

	# Bright HDR impact flash sphere
	_core_mesh = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.16 * _size
	sphere.height = 0.32 * _size
	sphere.radial_segments = 12
	sphere.rings = 6
	_core_mesh.mesh = sphere
	_core_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_core_mat = _make_unshaded_mat(CORE_COLOR)
	_core_mesh.material_override = _core_mat
	add_child(_core_mesh)

	# Crossed slash streak
	_streak_mesh = MeshInstance3D.new()
	var streak_box := BoxMesh.new()
	streak_box.size = Vector3(0.9 * _size, 0.045 * _size, 0.045 * _size)
	_streak_mesh.mesh = streak_box
	_streak_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_streak_mesh.rotation = Vector3(randf_range(-0.4, 0.4), atan2(_direction.x, _direction.z) + PI * 0.5, randf_range(-0.35, 0.35))
	_streak_mat = _make_unshaded_mat(primary)
	_streak_mesh.material_override = _streak_mat
	add_child(_streak_mesh)

	# Shockwave ring on heavy hits & parries
	if _size >= HEAVY_SIZE or _tint.a > 0.0:
		_ring_mesh = MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.38
		torus.outer_radius = 0.44
		torus.rings = 24
		torus.ring_segments = 8
		_ring_mesh.mesh = torus
		_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ring_mesh.rotation.x = PI * 0.5
		_ring_mat = _make_unshaded_mat(primary)
		_ring_mesh.material_override = _ring_mat
		add_child(_ring_mesh)

	_add_sparks(primary)
	_add_shards()

	get_tree().create_timer(FREE_AFTER, false).timeout.connect(queue_free)


func _process(delta: float) -> void:
	if _age >= BURST_TIME:
		if is_instance_valid(_core_mesh):
			_core_mesh.visible = false
		if is_instance_valid(_streak_mesh):
			_streak_mesh.visible = false
		if is_instance_valid(_ring_mesh):
			_ring_mesh.visible = false
		return

	_age += delta
	var t := clampf(_age / BURST_TIME, 0.0, 1.0)
	var fade := 1.0 - t * t

	_core_mesh.scale = Vector3.ONE * lerpf(1.2, 0.1, t)
	_core_mat.albedo_color.a = fade

	_streak_mesh.scale = Vector3(lerpf(0.6, 1.6, ease(t, 0.35)), 1.0 - t * 0.7, 1.0 - t * 0.7)
	_streak_mat.albedo_color.a = fade

	if _ring_mesh:
		var r := lerpf(0.25, 1.9, ease(t, 0.3)) * _size
		_ring_mesh.scale = Vector3(r, r, r)
		_ring_mat.albedo_color.a = fade * 0.85


func _add_sparks(color: Color) -> void:
	var p := CPUParticles3D.new()
	p.amount = maxi(int(12 * _size), 6)
	p.lifetime = 0.32
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = (_direction + Vector3(0.0, 0.35, 0.0)).normalized()
	p.spread = 58.0
	p.initial_velocity_min = 3.5 * _size
	p.initial_velocity_max = 7.5 * _size
	p.gravity = Vector3(0.0, -14.0, 0.0)
	p.damping_min = 2.0
	p.damping_max = 5.0
	p.particle_flag_align_y = true
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.3

	var m := BoxMesh.new()
	m.size = Vector3(0.03, 0.22 * _size, 0.03)
	m.material = _make_unshaded_mat(color)
	p.mesh = m
	add_child(p)
	p.emitting = true


func _add_shards() -> void:
	var p := CPUParticles3D.new()
	p.amount = maxi(int(6 * _size), 4)
	p.lifetime = 0.48
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = (_direction + Vector3(0.0, 0.45, 0.0)).normalized()
	p.spread = 70.0
	p.initial_velocity_min = 2.4 * _size
	p.initial_velocity_max = 5.2 * _size
	p.gravity = Vector3(0.0, -16.0, 0.0)
	p.angular_velocity_min = -420.0
	p.angular_velocity_max = 420.0

	var m := BoxMesh.new()
	m.size = Vector3(0.07 * _size, 0.07 * _size, 0.03 * _size)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = SHARD_COLOR
	m.material = mat
	p.mesh = m
	add_child(p)
	p.emitting = true


func _make_unshaded_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.albedo_color = color
	return mat
