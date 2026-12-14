class_name ElectricCharge3D
extends Node3D

## Windup electric charge & stepped sky leader bolt for the finisher attack.
## Directly adapts Sprite Fusion's `crackle()` (high-frequency jagged arcs
## hugging the weapon blade and body) and `strike()`'s `LEAD` phase (a stepped
## blue-cyan leader bolt descending from the sky onto the target strike zone
## right before impact).

var attacker: Node3D
var weapon_node: Node3D
var owner_time: TimeScaleComponent
var duration: float = 0.42
var strike_offset: Vector3 = Vector3(0.0, 0.0, 1.45)
var sky_height: float = 8.5
var leader_fraction: float = 0.42
var _spawn_pos: Vector3 = Vector3.ZERO

var _elapsed: float = 0.0
var _step_idx: int = -1
var _crackle_mesh: MeshInstance3D
var _crackle_mat: ShaderMaterial
var _leader_mesh: MeshInstance3D
var _leader_mat: ShaderMaterial
var _light: OmniLight3D
var _particles: ElectricParticles3D
var _leader_built: bool = false
var _stopped: bool = false


static func spawn(
		world_parent: Node,
		attacker_node: Node3D,
		weapon: Node3D,
		time_comp: TimeScaleComponent,
		charge_duration: float,
		local_strike_offset: Vector3,
		bolt_sky_height: float = 8.5
) -> ElectricCharge3D:
	var fx := ElectricCharge3D.new()
	fx.attacker = attacker_node
	fx.weapon_node = weapon
	fx.owner_time = time_comp
	fx.duration = maxf(charge_duration, 0.08)
	fx.strike_offset = local_strike_offset
	fx.sky_height = bolt_sky_height
	if is_instance_valid(attacker_node):
		fx._spawn_pos = attacker_node.global_position
	world_parent.add_child(fx)
	fx.global_position = fx._spawn_pos
	return fx


func _ready() -> void:
	global_position = _spawn_pos
	_particles = ElectricParticles3D.new()
	_particles.ground_y = global_position.y
	add_child(_particles)

	_crackle_mesh = MeshInstance3D.new()
	_crackle_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_crackle_mat = ElectricBoltMesh.make_bolt_material()
	_crackle_mesh.material_override = _crackle_mat
	add_child(_crackle_mesh)

	_leader_mesh = MeshInstance3D.new()
	_leader_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_leader_mesh.visible = false
	_leader_mat = ElectricBoltMesh.make_bolt_material()
	_leader_mat.set_shader_parameter(&"leader_mode", 1.0)
	_leader_mesh.material_override = _leader_mat
	add_child(_leader_mesh)

	_light = OmniLight3D.new()
	_light.light_color = Color(0.42, 0.74, 1.0)
	_light.light_energy = 0.4
	_light.light_specular = 0.18
	_light.omni_range = 4.5
	_light.omni_attenuation = 1.6
	_light.shadow_enabled = false
	add_child(_light)

	_rebuild_crackle()


func stop_now() -> void:
	_stopped = true
	if is_instance_valid(_crackle_mesh):
		_crackle_mesh.visible = false
	if is_instance_valid(_leader_mesh):
		_leader_mesh.visible = false
	if is_instance_valid(_light):
		_light.visible = false


func _process(delta: float) -> void:
	var dt := delta
	if is_instance_valid(owner_time):
		dt *= owner_time.scale
	_elapsed += dt
	_particles.step(dt)

	if _stopped or not is_instance_valid(attacker):
		if not _particles.has_active_particles():
			queue_free()
		return

	global_position = attacker.global_position
	_particles.ground_y = global_position.y

	var progress := clampf(_elapsed / duration, 0.0, 1.0)
	var step_idx := int(floor(_elapsed * 20.0))
	if step_idx != _step_idx:
		_step_idx = step_idx
		_rebuild_crackle()

	var flicker := 0.65 + 0.35 * sin(_elapsed * 57.0)
	_crackle_mat.set_shader_parameter(&"intensity", (0.45 + 0.65 * progress) * flicker)

	# Position glow near sword blade if available, otherwise chest height.
	var glow_local := Vector3(0.0, 1.2, 0.35)
	if is_instance_valid(weapon_node):
		glow_local = to_local(weapon_node.to_global(Vector3(0.0, 0.55, 0.0)))
	_light.position = glow_local
	_light.light_energy = (0.8 + 2.8 * progress) * flicker

	# Stepped sky leader bolt descends during the final `leader_fraction` of windup.
	var lead_start := 1.0 - leader_fraction
	if progress >= lead_start:
		var lead_u := clampf((progress - lead_start) / maxf(leader_fraction, 0.01), 0.0, 1.0)
		# Quantize into 9 steps with pow(..., 1.3), matching lightning.ts line 112!
		var stepped := pow(floor(lead_u * 9.0) / 9.0, 1.3)
		if not _leader_built:
			_build_leader_bolt()
			_leader_built = true
		_leader_mesh.visible = true
		_leader_mat.set_shader_parameter(&"reveal", maxf(stepped, 0.14))
		_leader_mat.set_shader_parameter(&"intensity", 0.55 + 0.45 * sin(_elapsed * 52.0))

	if _elapsed >= duration + 0.04:
		stop_now()


func _rebuild_crackle() -> void:
	var all_paths: Array[ElectricBoltMesh.BoltPath] = []
	var has_weapon := is_instance_valid(weapon_node)

	# 1. Weapon blade arcs (hugging the sword from hilt to tip along +Y).
	if has_weapon:
		for i in 3:
			var y0 := randf_range(0.05, 0.45)
			var y1 := clampf(y0 + randf_range(0.28, 0.6), 0.25, 0.98)
			var r0 := randf_range(0.04, 0.14)
			var r1 := randf_range(0.04, 0.16)
			var a0 := randf_range(0.0, TAU)
			var a1 := a0 + randf_range(-1.6, 1.6)
			var p0 := to_local(weapon_node.to_global(Vector3(cos(a0) * r0, y0, sin(a0) * r0)))
			var p1 := to_local(weapon_node.to_global(Vector3(cos(a1) * r1, y1, sin(a1) * r1)))
			all_paths.append_array(ElectricBoltMesh.generate_bolt(p0, p1, 0.36, 0.28, 0.9, 0, 1))

		# Occasional plasma spark popping off the charged blade.
		if randf() < 0.65:
			var spark_w := weapon_node.to_global(Vector3(0.0, randf_range(0.2, 0.9), 0.0))
			_particles.spawn_spark(
				spark_w,
				Vector3(randf_range(-2.2, 2.2), randf_range(0.6, 2.8), randf_range(-2.2, 2.2)),
				randf_range(0.12, 0.28),
				true
			)

	# 2. Body silhouette crackle + occasional foot-to-ground grounding arc (crackle() line 313).
	for i in 2:
		var a := randf_range(0.0, TAU)
		var h0 := randf_range(0.4, 1.45)
		var r := randf_range(0.28, 0.48)
		var p0 := Vector3(cos(a) * r, h0, sin(a) * r)
		var a2 := a + randf_range(-1.1, 1.1)
		var p1 := Vector3(cos(a2) * (r + randf_range(0.0, 0.2)), clampf(h0 + randf_range(-0.45, 0.45), 0.12, 1.75), sin(a2) * (r + randf_range(0.0, 0.2)))
		all_paths.append_array(ElectricBoltMesh.generate_bolt(p0, p1, 0.4, 0.2, 0.72, 0, 1))

	if randf() < 0.45:
		var ga := randf_range(0.0, TAU)
		var foot_p := Vector3(cos(ga) * 0.28, 0.32, sin(ga) * 0.28)
		var ground_p := Vector3(cos(ga) * randf_range(0.35, 0.78), 0.04, sin(ga) * randf_range(0.35, 0.78))
		all_paths.append_array(ElectricBoltMesh.generate_bolt(foot_p, ground_p, 0.42, 0.25, 0.75, 0, 1))

	_crackle_mesh.mesh = ElectricBoltMesh.build_mesh(all_paths, 0.042)


func _build_leader_bolt() -> void:
	var forward := Vector3.BACK
	if attacker.get(&"facing_dir") is Vector3:
		var fdir := attacker.get(&"facing_dir") as Vector3
		if fdir.length_squared() > 0.001:
			forward = Vector3(fdir.x, 0.0, fdir.z).normalized()
	var yaw := atan2(forward.x, forward.z)
	var target_local := Basis(Vector3.UP, yaw) * strike_offset
	var top_pt := target_local + Vector3(randf_range(-0.6, 0.6), sky_height, randf_range(-0.6, 0.6))
	var bot_pt := target_local + Vector3(0.0, 0.08, 0.0)
	var paths := ElectricBoltMesh.generate_bolt(top_pt, bot_pt, 0.22, 0.6, 1.0, 0, 2)
	_leader_mesh.mesh = ElectricBoltMesh.build_mesh(paths, 0.075)
