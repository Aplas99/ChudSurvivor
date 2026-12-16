class_name FlameSlamFinisherVfxData
extends AttackVfxData

## Swappable Combo 3 Finisher: FLAME SLAM.
## Slams a fiery shockwave into the ground, applying Burn to all enemies in the
## blast zone and immediately triggering DoT spread tendrils (scaled by Superspreader).

const BURN_RING_MAT: ShaderMaterial = preload("res://vfx/fire/mat_burn_aura_ring.tres")

@export var strike_offset: Vector3 = Vector3(0.0, 0.0, 1.45)
@export var slam_radius: float = 3.8
@export var burn_stacks_applied: int = 2
@export var burn_dps_per_stack: float = 7.5
@export var aoe_damage_multiplier: float = 0.78
@export var trigger_screen_shake: float = 0.40


func _init() -> void:
	hit_spark_tint = Color(3.6, 1.45, 0.35, 1.0)
	suppress_default_hit_spark = false


func on_attack_trigger(
		attacker: Node3D,
		_attack: Resource,
		_owner_time: TimeScaleComponent,
		_start_handle: Node = null
) -> void:
	var world_parent := resolve_world_parent(attacker)
	if world_parent == null:
		return

	var forward := _get_attacker_forward(attacker)
	var yaw := atan2(forward.x, forward.z)
	var impact_pos := attacker.global_position + Basis(Vector3.UP, yaw) * strike_offset

	var cards := attacker.get(&"cards") as CardLoadoutComponent
	var eff_radius := slam_radius + (cards.passive_radius_flat if cards else 0.0)
	var pwr := cards.passive_power_multiplier if cards else 1.0
	var base_weapon := _get_base_weapon_damage(attacker)
	var eff_melee := cards.get_effective_melee_damage(base_weapon) if cards else base_weapon
	var aoe_dmg := eff_melee * aoe_damage_multiplier * pwr
	var eff_dps := burn_dps_per_stack * pwr

	AudioManager.play_sfx_at(attacker, &"burn_pulse", impact_pos)
	_spawn_flame_ring_vfx(world_parent, impact_pos, eff_radius)
	PulseIndicator3D.spawn(world_parent, impact_pos + Vector3(0.0, 1.1, 0.0), Color(3.8, 1.5, 0.3, 1.0), "FLAME SLAM", 1.75)

	var targets := _find_enemies_in_radius(attacker, impact_pos, eff_radius)
	var spread_sources: Array[StatusEffectComponent] = []
	for enemy in targets:
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc == null or hc.is_dead():
			continue
		hc.take_damage(aoe_dmg, null)
		DamageNumber3D.spawn(world_parent, enemy.global_position + Vector3(0.0, 1.25, 0.0), hc.last_damage_taken, 1.2)
		HitSpark3D.spawn(world_parent, enemy.global_position + Vector3(0.0, 0.95, 0.0), (enemy.global_position - impact_pos).normalized(), 1.2, hit_spark_tint)
		var st := StatusEffectComponent.ensure(enemy)
		st.apply_burn(burn_stacks_applied, eff_dps, StatusEffectComponent.BURN_BASE_DURATION, attacker)
		if not hc.is_dead():
			spread_sources.append(st)

	# Actively trigger Burn DoT spread from slammed targets to nearby enemies.
	for st in spread_sources:
		if is_instance_valid(st):
			st.trigger_burn_spread(1, 0.8)

	if trigger_screen_shake > 0.0:
		_add_camera_trauma(attacker, trigger_screen_shake)


func _spawn_flame_ring_vfx(parent: Node, ground_pos: Vector3, radius: float) -> void:
	var host := Node3D.new()
	host.name = &"FlameSlamRingVfx"
	parent.add_child(host)
	host.global_position = ground_pos

	var ring := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	ring.mesh = quad
	ring.rotation.x = -PI * 0.5
	ring.position = Vector3(0.0, 0.08, 0.0)
	ring.scale = Vector3(radius * 0.4, radius * 0.4, 1.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := BURN_RING_MAT.duplicate() as ShaderMaterial
	mat.set_shader_parameter(&"aura_radius", radius)
	mat.set_shader_parameter(&"pulse_progress", 0.0)
	ring.material_override = mat
	host.add_child(ring)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.48, 0.14)
	light.light_energy = 4.5
	light.omni_range = radius * 2.0
	light.position = Vector3(0.0, 0.6, 0.0)
	light.shadow_enabled = false
	host.add_child(light)

	var tween := host.create_tween()
	tween.tween_property(ring, ^"scale", Vector3(radius * 2.15, radius * 2.15, 1.0), 0.34) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_method(func(v: float) -> void:
		if is_instance_valid(mat):
			mat.set_shader_parameter(&"pulse_progress", v)
	, 0.0, 1.0, 0.38)
	tween.parallel().tween_property(light, ^"light_energy", 0.0, 0.42)
	tween.tween_callback(host.queue_free)


func _get_base_weapon_damage(attacker: Node3D) -> float:
	var w: Variant = attacker.get(&"weapon")
	return float(w.base_damage) if (w is WeaponData) else 12.0


func _get_attacker_forward(attacker: Node3D) -> Vector3:
	var fdir_var: Variant = attacker.get(&"facing_dir")
	if fdir_var is Vector3:
		var fdir := fdir_var as Vector3
		fdir.y = 0.0
		if fdir.length_squared() > 0.001:
			return fdir.normalized()
	return Vector3.BACK


func _find_enemies_in_radius(attacker: Node3D, origin: Vector3, radius: float) -> Array[Node3D]:
	var result: Array[Node3D] = []
	if not attacker.is_inside_tree():
		return result
	var max_sq := radius * radius
	for node in attacker.get_tree().get_nodes_in_group(&"enemies"):
		if not (node is Node3D) or node == attacker:
			continue
		var enemy := node as Node3D
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc and hc.is_dead():
			continue
		var flat := Vector2(enemy.global_position.x - origin.x, enemy.global_position.z - origin.z)
		if flat.length_squared() <= max_sq:
			result.append(enemy)
	return result


func _add_camera_trauma(from: Node, amount: float) -> void:
	if not from.is_inside_tree():
		return
	var cam := from.get_viewport().get_camera_3d()
	var cur: Node = cam
	while cur != null:
		if cur.has_method(&"add_trauma"):
			cur.call(&"add_trauma", amount)
			return
		cur = cur.get_parent()
