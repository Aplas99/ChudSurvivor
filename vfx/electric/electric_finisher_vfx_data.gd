class_name ElectricFinisherVfxData
extends AttackVfxData

## Sprite Fusion-based 3D Electric Attack VFX configuration for melee finishers.
## - Windup: ElectricCharge3D crackles along the sword blade & body, dropping a
##   stepped blue-cyan leader bolt onto the forward strike zone.
## - Trigger: ElectricStrike3D slams a forked sky-to-ground lightning bolt onto
##   the finisher impact zone with shockwave ring, ground crawls, bouncing
##   cyan+amber sparks, violet smoke, scorch mark, and subtle camera shake.
## - Hit: ElectricImpact3D erupts with a 7-bolt electric star, shockwave ring,
##   electrified target crackle, and visual chain-lightning arcs to nearby enemies.

@export_group("Strike Placement")
## Local offset in attacker space (+Z forward) where the lightning bolt strikes.
@export var strike_offset: Vector3 = Vector3(0.0, 0.0, 1.45)
@export var sky_height: float = 8.5

@export_group("Strike Look")
@export_range(1, 3) var stroke_count: int = 2
@export_range(0.8, 5.0) var ring_radius: float = 2.6
@export_range(0.5, 4.0) var scorch_radius: float = 1.65
@export_range(8, 80) var spark_count: int = 36
@export_range(0.04, 0.35) var bolt_half_width: float = 0.14
@export_range(0.5, 2.0) var intensity_scale: float = 1.0
@export_range(0.0, 0.6) var trigger_screen_shake: float = 0.28

@export_group("On-Hit & Chain Arcs")
@export_range(0.5, 2.5) var hit_impact_size: float = 1.35
@export_range(0.0, 8.0) var chain_visual_radius: float = 4.5
@export_range(0, 4) var max_chain_hops: int = 2


func _init() -> void:
	hit_spark_tint = Color(1.2, 2.5, 4.0, 1.0)
	suppress_default_hit_spark = true


func on_attack_start(
		attacker: Node3D,
		attack: Resource,
		owner_time: TimeScaleComponent,
		attack_speed_mult: float = 1.0
) -> Node:
	var world_parent := resolve_world_parent(attacker)
	if world_parent == null:
		return null

	var atk := attack as AttackData
	var trigger_frames := float(atk.get_vfx_frame()) if atk else 25.0
	var speed := maxf(attack_speed_mult, 0.1)
	var charge_dur := maxf((trigger_frames / AttackData.FPS) / speed, 0.1)
	var weapon_node := _find_weapon_node(attacker)
	AudioManager.play_sfx(attacker, &"electric_charge")

	return ElectricCharge3D.spawn(
		world_parent,
		attacker,
		weapon_node,
		owner_time,
		charge_dur,
		strike_offset,
		sky_height
	)


func on_attack_trigger(
		attacker: Node3D,
		_attack: Resource,
		owner_time: TimeScaleComponent,
		start_handle: Node = null
) -> void:
	if is_instance_valid(start_handle) and start_handle.has_method(&"stop_now"):
		start_handle.call(&"stop_now")
	var audio := AudioManager.get_service(attacker)
	if audio:
		audio.stop_cue(&"electric_charge")

	var world_parent := resolve_world_parent(attacker)
	if world_parent == null:
		return

	var forward := _get_attacker_forward(attacker)
	var yaw := atan2(forward.x, forward.z)
	var world_offset := Basis(Vector3.UP, yaw) * strike_offset
	var ground_pos := attacker.global_position + world_offset

	ElectricStrike3D.spawn(
		world_parent,
		ground_pos,
		{
			"sky_height": sky_height,
			"stroke_count": stroke_count,
			"ring_radius": ring_radius,
			"scorch_radius": scorch_radius,
			"spark_count": spark_count,
			"bolt_half_width": bolt_half_width,
			"intensity_scale": intensity_scale,
		},
		owner_time
	)

	if trigger_screen_shake > 0.0:
		_add_camera_trauma(attacker, trigger_screen_shake)
	AudioManager.play_sfx_at(attacker, &"electric_strike", ground_pos)


func on_attack_hit(
		attacker: Node3D,
		target: Node,
		contact_pos: Vector3,
		_attack: Resource,
		owner_time: TimeScaleComponent
) -> void:
	var world_parent := resolve_world_parent(attacker)
	if world_parent == null:
		return

	var target_3d := target as Node3D
	var chain_nodes := _find_chain_targets(attacker, target_3d)
	ElectricImpact3D.spawn(
		world_parent,
		contact_pos,
		target_3d,
		chain_nodes,
		hit_impact_size,
		owner_time
	)

	# Chain hops deal minor lightning damage, apply Shock, and can detonate Plasma.
	if not chain_nodes.is_empty() and attacker != null:
		AudioManager.play_sfx_at(attacker, &"electric_chain", contact_pos)
		var w: Variant = attacker.get(&"weapon")
		var c: Variant = attacker.get(&"cards")
		var base_dmg: float = float(w.base_damage) if (w is WeaponData) else 18.0
		var chain_dmg: float = (c.get_effective_melee_damage(base_dmg) if (c is CardLoadoutComponent) else base_dmg) * 0.45
		var chain_ctx := HitContext.create(attacker, &"electric_finisher_chain", &"lightning", &"lightning", 1)
		chain_ctx.status_element = &"lightning"
		chain_ctx.status_amount = 35.0
		for chained in chain_nodes:
			var chc := chained.get_node_or_null(^"HealthComponent") as HealthComponent
			if chc and not chc.is_dead():
				chc.take_damage(chain_dmg, null)
				DamageNumber3D.spawn(world_parent, chained.global_position + Vector3(0.0, 1.2, 0.0), chc.last_damage_taken, 1.05)
				ReactionResolver.resolve_hit(attacker, chained, chc.last_damage_taken, chain_ctx)


func _find_weapon_node(attacker: Node3D) -> Node3D:
	var weapon := attacker.get_node_or_null(^"ModelPivot/RightHandSocket/Weapon") as Node3D
	if weapon:
		return weapon
	return attacker.get_node_or_null(^"ModelPivot") as Node3D


func _get_attacker_forward(attacker: Node3D) -> Vector3:
	var fdir_var: Variant = attacker.get(&"facing_dir")
	if fdir_var is Vector3:
		var fdir := fdir_var as Vector3
		fdir.y = 0.0
		if fdir.length_squared() > 0.001:
			return fdir.normalized()
	return Vector3.BACK


func _find_chain_targets(attacker: Node3D, primary: Node3D) -> Array[Node3D]:
	var result: Array[Node3D] = []
	var bonus_bounces := 0
	var c: Variant = attacker.get(&"cards") if attacker != null else null
	if c is CardLoadoutComponent:
		bonus_bounces = (c as CardLoadoutComponent).bonus_lightning_bounces
	var effective_hops := max_chain_hops + maxi(bonus_bounces, 0)
	if primary == null or effective_hops <= 0 or chain_visual_radius <= 0.0 or not attacker.is_inside_tree():
		return result

	var candidates: Array[Dictionary] = []
	var origin := primary.global_position
	var max_dist_sq := chain_visual_radius * chain_visual_radius
	for node in attacker.get_tree().get_nodes_in_group(&"enemies"):
		if node == primary or node == attacker or not (node is Node3D):
			continue
		var enemy := node as Node3D
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc and hc.is_dead():
			continue
		var d_sq := origin.distance_squared_to(enemy.global_position)
		if d_sq <= max_dist_sq:
			candidates.append({"node": enemy, "dist_sq": d_sq})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist_sq"]) < float(b["dist_sq"])
	)
	for i in mini(effective_hops, candidates.size()):
		result.append(candidates[i]["node"] as Node3D)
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
