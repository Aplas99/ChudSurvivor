class_name VenomRendFinisherVfxData
extends AttackVfxData

## Swappable Combo 3 Finisher: VENOM REND.
## Releases a corrosive poison/shadow wave using existing ShadowVfx3D and
## DotSpreadTendril3D (Style.POISON & Style.SHADOW), applying virulent DoT +
## damage-amplifying vulnerability and launching toxic tendrils to nearby enemies.

@export var strike_offset: Vector3 = Vector3(0.0, 0.0, 1.5)
@export var wave_radius: float = 4.2
@export var aoe_damage_multiplier: float = 0.72
@export var venom_dps_per_stack: float = 7.0
@export var trigger_screen_shake: float = 0.34


func _init() -> void:
	hit_spark_tint = Color(0.65, 3.2, 1.1, 1.0)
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
	var eff_radius := wave_radius + (cards.passive_radius_flat if cards else 0.0) + (cards.dot_spread_radius * 0.5 if cards else 0.0)
	var pwr := cards.passive_power_multiplier if cards else 1.0
	var base_weapon := _get_base_weapon_damage(attacker)
	var eff_melee := cards.get_effective_melee_damage(base_weapon) if cards else base_weapon
	var wave_dmg := eff_melee * aoe_damage_multiplier * pwr
	var eff_dps := venom_dps_per_stack * pwr

	AudioManager.play_sfx_at(attacker, &"hit_heavy", impact_pos)
	PulseIndicator3D.spawn(world_parent, impact_pos + Vector3(0.0, 1.1, 0.0), Color(0.75, 3.2, 1.35, 1.0), "VENOM REND", 1.7)

	# Ground shadow vortex burst at the impact point.
	var burst_anchor := Node3D.new()
	burst_anchor.name = &"VenomRendAnchor"
	world_parent.add_child(burst_anchor)
	burst_anchor.global_position = impact_pos
	ShadowVfx3D.attach(burst_anchor, eff_radius * 0.65, 0.65)
	var cleanup_tween := burst_anchor.create_tween()
	cleanup_tween.tween_interval(1.1)
	cleanup_tween.tween_callback(burst_anchor.queue_free)

	var targets := _find_enemies_in_radius(attacker, impact_pos, eff_radius)
	var origin_elev := impact_pos + Vector3(0.0, 0.95, 0.0)
	for i in targets.size():
		var enemy := targets[i]
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc == null or hc.is_dead():
			continue
		hc.take_damage(wave_dmg, null)
		DamageNumber3D.spawn(world_parent, enemy.global_position + Vector3(0.0, 1.25, 0.0), hc.last_damage_taken, 1.15)

		# Alternate poison & shadow tendrils visibly lashing from impact into targets.
		var style := DotSpreadTendril3D.Style.POISON if (i % 2 == 0) else DotSpreadTendril3D.Style.SHADOW
		DotSpreadTendril3D.spawn(world_parent, origin_elev, enemy, style, 0.30)
		ShadowVfx3D.attach(enemy, 1.35, 2.4)

		var st := StatusEffectComponent.ensure(enemy)
		st.apply_poison(2, eff_dps, 4.5, attacker)
		st.apply_shock(1, 3.5)
		st.trigger_poison_spread(1, 0.8)

	if trigger_screen_shake > 0.0:
		_add_camera_trauma(attacker, trigger_screen_shake)


func on_attack_hit(
		attacker: Node3D,
		target: Node,
		contact_pos: Vector3,
		_attack: Resource,
		_owner_time: TimeScaleComponent
) -> void:
	if target is Node3D:
		ShadowVfx3D.attach(target as Node3D, 1.45, 2.6)
		var world_parent := resolve_world_parent(attacker)
		if world_parent:
			DotSpreadTendril3D.spawn(world_parent, contact_pos, target as Node3D, DotSpreadTendril3D.Style.POISON, 0.28)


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
