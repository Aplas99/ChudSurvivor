class_name PlasmaBlast3D
extends Node3D

## 3D PLASMA elemental reaction VFX (Lightning + Burning) built from Sprite
## Fusion's `energy.ts` (`RAMPS.pink`) + `lightning.ts` chain `hop()` arcs:
## - Superheated white-pink-magenta plasma detonation orb.
## - Dual expanding jagged magenta-violet shockwave rings (floor + tilted halo).
## - Magenta-violet forked plasma chain arcs leaping to every chained enemy.
## - Mixed neon-pink plasma & fiery amber bouncing spark streaks + magenta light.

const ELECTRIC_RING_SHADER: Shader = preload("res://vfx/electric/electric_ring.gdshader")
const STAR_SHADER: Shader = preload("res://vfx/pickup/pickup_star.gdshader")

# Sprite Fusion `energy.ts` `RAMPS.pink`:
const PINK_WHITE := Color(1.0, 1.0, 1.0)
const PINK_LIGHT := Color(1.0, 0.62, 0.894)   # #ff9ee4
const PINK_MID := Color(1.0, 0.373, 0.816)    # #ff5fd0
const PINK_OUTER := Color(0.541, 0.169, 0.69) # #8a2bb0

var _spawn_pos: Vector3 = Vector3.ZERO
var _ground_y: float = 0.0
var _primary_target: Node3D
var _chain_targets: Array[Node3D] = []
var _owner_time: TimeScaleComponent
var _elapsed: float = 0.0
var _arc_step: int = -1

var _core_orb: MeshInstance3D
var _core_mat: StandardMaterial3D
var _floor_ring: MeshInstance3D
var _floor_ring_mat: ShaderMaterial
var _tilt_ring: MeshInstance3D
var _tilt_ring_mat: ShaderMaterial
var _arc_mesh: MeshInstance3D
var _arc_mat: ShaderMaterial
var _light: OmniLight3D
var _particles: ElectricParticles3D


static func spawn(
		parent: Node,
		origin: Vector3,
		primary: Node3D,
		chained_enemies: Array[Node3D] = [],
		floor_y: float = 0.0,
		time_comp: TimeScaleComponent = null
) -> PlasmaBlast3D:
	var fx := PlasmaBlast3D.new()
	fx._spawn_pos = origin
	fx._ground_y = floor_y
	fx._primary_target = primary
	fx._chain_targets = chained_enemies
	fx._owner_time = time_comp
	parent.add_child(fx)
	fx.global_position = origin
	return fx


func _ready() -> void:
	global_position = _spawn_pos
	_particles = ElectricParticles3D.new()
	_particles.ground_y = _ground_y
	add_child(_particles)

	_build_core()
	_build_rings()
	_build_arcs()
	_build_light()
	_spawn_plasma_sparks()
	_rebuild_arcs()


func _process(delta: float) -> void:
	var dt := delta
	if is_instance_valid(_owner_time):
		dt *= _owner_time.scale
	_elapsed += dt
	_particles.step(dt)

	# Superheated core flash: quick punch-out then shrink (0..0.18s).
	if _elapsed < 0.18:
		var t := _elapsed / 0.18
		_core_orb.visible = true
		var s := lerpf(0.45, 1.15, sin(t * PI))
		_core_orb.scale = Vector3.ONE * s
		_core_mat.albedo_color = Color(2.4, 1.0 + 1.2 * (1.0 - t), 2.3, 1.0 - t * t)
	else:
		_core_orb.visible = false

	# Dual jagged magenta shockwave rings (0..0.40s).
	if _elapsed < 0.40:
		var u := clampf(_elapsed / 0.40, 0.0, 1.0)
		_floor_ring.visible = true
		_floor_ring_mat.set_shader_parameter(&"progress", u)
		_tilt_ring.visible = true
		_tilt_ring_mat.set_shader_parameter(&"progress", clampf(u * 1.15, 0.0, 1.0))
	else:
		_floor_ring.visible = false
		_tilt_ring.visible = false

	# Magenta-violet plasma chain & radial arcs (0..0.42s live, 0.42..0.60s dotted afterglow).
	if _elapsed < 0.60:
		if _elapsed < 0.42:
			var step := int(floor(_elapsed * 24.0))
			if step != _arc_step:
				_arc_step = step
				_rebuild_arcs()
			var flick := 0.78 + 0.22 * sin(_elapsed * 58.0)
			_arc_mesh.visible = true
			_arc_mat.set_shader_parameter(&"intensity", flick)
			_arc_mat.set_shader_parameter(&"afterglow", 0.0)
		else:
			_arc_mesh.visible = true
			_arc_mat.set_shader_parameter(&"afterglow", clampf((_elapsed - 0.42) / 0.18, 0.0, 1.0))
	else:
		_arc_mesh.visible = false

	_light.light_energy = 4.6 * exp(-_elapsed * 5.0)
	_light.visible = _light.light_energy > 0.04

	if _elapsed >= 0.75 and not _particles.has_active_particles():
		queue_free()


func _build_core() -> void:
	_core_orb = MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.36
	sph.height = 0.72
	sph.radial_segments = 12
	sph.rings = 6
	_core_orb.mesh = sph
	_core_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_core_mat = StandardMaterial3D.new()
	_core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_core_mat.no_depth_test = true
	_core_mat.albedo_color = Color(3.6, 2.2, 3.6, 1.0)
	_core_orb.material_override = _core_mat
	add_child(_core_orb)


func _build_rings() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(6.4, 6.4)

	_floor_ring = MeshInstance3D.new()
	_floor_ring.mesh = quad
	_floor_ring.rotation.x = -PI * 0.5
	_floor_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_floor_ring_mat = _make_plasma_ring_mat()
	_floor_ring.material_override = _floor_ring_mat
	add_child(_floor_ring)
	_floor_ring.global_position = Vector3(_spawn_pos.x, _ground_y + 0.11, _spawn_pos.z)

	_tilt_ring = MeshInstance3D.new()
	_tilt_ring.mesh = quad
	_tilt_ring.scale = Vector3(0.65, 0.65, 0.65)
	_tilt_ring.rotation = Vector3(0.65, randf_range(0.0, TAU), 0.35)
	_tilt_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tilt_ring_mat = _make_plasma_ring_mat()
	_tilt_ring.material_override = _tilt_ring_mat
	add_child(_tilt_ring)


func _make_plasma_ring_mat() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = ELECTRIC_RING_SHADER
	mat.set_shader_parameter(&"early_color", PINK_WHITE)
	mat.set_shader_parameter(&"late_color", PINK_MID)
	mat.set_shader_parameter(&"rim_color", PINK_OUTER)
	mat.set_shader_parameter(&"hdr_boost", 1.75)
	return mat


func _build_arcs() -> void:
	_arc_mesh = MeshInstance3D.new()
	_arc_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arc_mat = ElectricBoltMesh.make_bolt_material()
	_arc_mat.set_shader_parameter(&"core_color", PINK_WHITE)
	_arc_mat.set_shader_parameter(&"mid_color", PINK_LIGHT)
	_arc_mat.set_shader_parameter(&"branch_mid_color", PINK_MID)
	_arc_mat.set_shader_parameter(&"outer_color", PINK_OUTER)
	_arc_mat.set_shader_parameter(&"core_hdr", 3.2)
	_arc_mat.set_shader_parameter(&"mid_hdr", 2.2)
	_arc_mat.set_shader_parameter(&"outer_hdr", 1.35)
	_arc_mesh.material_override = _arc_mat
	add_child(_arc_mesh)


func _rebuild_arcs() -> void:
	var paths: Array[ElectricBoltMesh.BoltPath] = []
	# Radial plasma star spikes around the detonation center.
	for i in 6:
		var a := (float(i) / 6.0) * TAU + randf_range(-0.22, 0.22)
		var elev := randf_range(-0.35, 0.75)
		var r := randf_range(1.0, 1.85)
		var tip := Vector3(cos(a) * cos(elev) * r, sin(elev) * r, sin(a) * cos(elev) * r)
		paths.append_array(ElectricBoltMesh.generate_bolt(Vector3.ZERO, tip, 0.30, 0.35, 0.9, 0, 1))

	# Arched plasma chain lightning hopping to every nearby chained target.
	var prev_world := _primary_target.global_position + Vector3(0.0, 1.0, 0.0) if is_instance_valid(_primary_target) else _spawn_pos
	for nxt in _chain_targets:
		if not is_instance_valid(nxt):
			continue
		var dst_world := nxt.global_position + Vector3(0.0, 1.0, 0.0)
		paths.append_array(ElectricBoltMesh.generate_hop(to_local(prev_world), to_local(dst_world), 0.24, 0.45, 1.0))
		prev_world = dst_world

	_arc_mesh.mesh = ElectricBoltMesh.build_mesh(paths, 0.075)


func _spawn_plasma_sparks() -> void:
	# Mix of hot fire-amber sparks (from Burn) and bright plasma streaks (from Lightning).
	for i in 24:
		var a := randf_range(0.0, TAU)
		var elev := randf_range(-0.15, 1.15)
		var spd := randf_range(3.2, 8.2)
		var vel := Vector3(cos(a) * cos(elev) * spd, sin(elev) * spd + 1.4, sin(a) * cos(elev) * spd)
		_particles.spawn_spark(_spawn_pos, vel, randf_range(0.22, 0.56), (i % 2) == 0)

	for i in 3:
		_particles.spawn_smoke(
			_spawn_pos + Vector3(randf_range(-0.25, 0.25), 0.0, randf_range(-0.25, 0.25)),
			Vector3(randf_range(-0.5, 0.5), randf_range(0.7, 1.4), randf_range(-0.5, 0.5)),
			randf_range(0.65, 1.15),
			0.32
		)


func _build_light() -> void:
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.42, 0.85)
	_light.light_energy = 4.6
	_light.light_specular = 0.16
	_light.omni_range = 7.5
	_light.omni_attenuation = 1.4
	_light.shadow_enabled = false
	add_child(_light)
