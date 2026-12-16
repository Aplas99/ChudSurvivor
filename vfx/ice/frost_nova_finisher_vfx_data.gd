class_name FrostNovaFinisherVfxData
extends AttackVfxData

## Swappable Combo 3 Finisher: FROST NOVA.
## Unleashes a heavy AoE Chill/Freeze burst around the impact point using
## existing ice VFX (ShatterBurst3D ice chunks, lances, and frost shockwave ring).

@export var strike_offset: Vector3 = Vector3(0.0, 0.0, 1.45)
@export var nova_radius: float = 3.8
@export var chill_amount: float = 75.0
@export var aoe_damage_multiplier: float = 0.72
@export var trigger_screen_shake: float = 0.36


func _init() -> void:
	hit_spark_tint = Color(0.95, 2.35, 3.8, 1.0)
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
	var eff_radius := nova_radius + (cards.passive_radius_flat if cards else 0.0)
	var pwr := cards.passive_power_multiplier if cards else 1.0
	var base_weapon := _get_base_weapon_damage(attacker)
	var eff_melee := cards.get_effective_melee_damage(base_weapon) if cards else base_weapon
	var aoe_dmg := eff_melee * aoe_damage_multiplier * pwr
	var eff_chill := chill_amount * pwr

	var targets := _find_enemies_in_radius(attacker, impact_pos, eff_radius)
	AudioManager.play_sfx_at(attacker, &"status_freeze", impact_pos)
	ShatterBurst3D.spawn(world_parent, impact_pos + Vector3(0.0, 0.9, 0.0), targets, impact_pos.y)
	PulseIndicator3D.spawn(world_parent, impact_pos + Vector3(0.0, 1.1, 0.0), Color(0.9, 2.5, 3.8, 1.0), "FROST NOVA", 1.7)

	for enemy in targets:
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc == null or hc.is_dead():
			continue
		hc.take_damage(aoe_dmg, null)
		DamageNumber3D.spawn(world_parent, enemy.global_position + Vector3(0.0, 1.25, 0.0), hc.last_damage_taken, 1.15)
		var st := StatusEffectComponent.ensure(enemy)
		st.apply_chill(eff_chill)

	if trigger_screen_shake > 0.0:
		_add_camera_trauma(attacker, trigger_screen_shake)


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
