class_name CardTriggerDispatcher
extends RefCounted

## All-rarity event trigger dispatcher for Normal, Advanced, and Legendary cards.
## Keeps event-triggered card behaviors decoupled from RedCardEffects so there
## is zero double-firing while supporting Perfect Dodge, Parry, On-Hit, and
## On-Kill build synergies.

const DODGE_LIGHTNING_RADIUS := 8.5
const PARRY_SHOCK_RADIUS := 4.8


static func on_perfect_dodge(
		player: Node3D,
		loadout: CardLoadoutComponent,
		_from_hitbox: HitboxComponent
) -> void:
	if player == null or loadout == null or not player.is_inside_tree():
		return

	# THUNDER STEP: Perfect Dodge calls down lightning on all nearby enemies,
	# applying Shock, bouncing via bonus_lightning_bounces, and detonating Plasma.
	var lightning_stacks := loadout.get_trigger_effect_stacks(&"perfect_dodge_lightning")
	if lightning_stacks > 0:
		_trigger_perfect_dodge_lightning(player, loadout, lightning_stacks)

	# NOTHING PERSONNEL (Perfect-Dodge Instant Finisher):
	# Primes the player's next LMB attack to jump straight to Combo 3 Finisher.
	if loadout.get_trigger_effect_stacks(&"perfect_dodge_finisher") > 0:
		if player is Player3D:
			(player as Player3D).next_attack_is_finisher = true
		var fx_parent := player.get_tree().current_scene if player.get_tree().current_scene else player.get_tree().root
		if fx_parent:
			PulseIndicator3D.spawn(
				fx_parent,
				player.global_position + Vector3(0.0, 1.55, 0.0),
				Color(1.0, 0.85, 0.3, 1.0),
				"FINISHER READY!",
				1.25
			)


static func on_parry(
		player: Node3D,
		loadout: CardLoadoutComponent,
		_from_hitbox: HitboxComponent
) -> void:
	if player == null or loadout == null or not player.is_inside_tree():
		return

	# PARRY PILLED: Perfect Parry emits a radial electric shock pulse.
	var shock_stacks := loadout.get_trigger_effect_stacks(&"parry_shock_pulse")
	if shock_stacks > 0:
		_trigger_parry_shock_pulse(player, loadout, shock_stacks)


static func on_attack_hit(
		player: Node3D,
		loadout: CardLoadoutComponent,
		target: Node,
		damage_dealt: float
) -> void:
	if player == null or loadout == null or not player.is_inside_tree():
		return
	if not (target is Node3D) or damage_dealt <= 0.0:
		return

	# Lightning infusion + bonus_lightning_bounces (from Mr. Electric + High Voltage / Stormcaller):
	# Normal combo & dash hits arc lightning to nearby enemies, applying Shock & detonating Plasma.
	# (Combo 3 ElectricFinisherVfxData already handles its own heavy chain bounces.)
	if loadout.weapon_infusion == &"lightning" and loadout.bonus_lightning_bounces > 0:
		var is_heavy_finisher := false
		if player is Player3D:
			var cur_atk := (player as Player3D)._current_attack
			is_heavy_finisher = cur_atk != null and cur_atk.is_heavy_finisher
		if not is_heavy_finisher:
			var target_3d := target as Node3D
			var exclude: Dictionary[int, bool] = {target_3d.get_instance_id(): true}
			var chain_targets := _find_chain_targets(player, target_3d, 4.5, loadout.bonus_lightning_bounces, exclude)
			if not chain_targets.is_empty():
				var fx_parent := player.get_tree().current_scene if player.get_tree().current_scene else player.get_tree().root
				var p_time := TimeScaleComponent.find(player)
				AudioManager.play_sfx_at(player, &"electric_chain", target_3d.global_position)
				if fx_parent:
					ElectricImpact3D.spawn(fx_parent, target_3d.global_position + Vector3(0.0, 1.0, 0.0), target_3d, chain_targets, 0.9, p_time)
				var bounce_dmg := maxf(damage_dealt * 0.35, 4.0)
				var bounce_ctx := HitContext.create(player, &"infused_lightning_chain", &"lightning", &"lightning", 1)
				bounce_ctx.status_element = &"lightning"
				bounce_ctx.status_amount = 25.0
				for chained in chain_targets:
					var chc := chained.get_node_or_null(^"HealthComponent") as HealthComponent
					if chc and not chc.is_dead():
						chc.take_damage(bounce_dmg, null)
						if fx_parent:
							DamageNumber3D.spawn(fx_parent, chained.global_position + Vector3(0.0, 1.2, 0.0), chc.last_damage_taken, 0.95)
						ReactionResolver.resolve_hit(player, chained, chc.last_damage_taken, bounce_ctx)


static func on_enemy_killed(
		_player: Node3D,
		_loadout: CardLoadoutComponent,
		_enemy: Node
) -> void:
	pass


static func on_combo3_finisher(
		_player: Node3D,
		_loadout: CardLoadoutComponent,
		_impact_pos: Vector3
) -> void:
	pass


static func _trigger_perfect_dodge_lightning(
		player: Node3D,
		loadout: CardLoadoutComponent,
		stacks: int
) -> void:
	var fx_parent := player.get_tree().current_scene if player.get_tree().current_scene else player.get_tree().root
	var w: Variant = player.get(&"weapon")
	var base_weapon: float = float(w.base_damage) if (w is WeaponData) else 18.0
	var p_time := TimeScaleComponent.find(player)
	var strike_dmg := loadout.get_effective_melee_damage(base_weapon) * (1.1 + 0.55 * float(stacks - 1))
	var radius := DODGE_LIGHTNING_RADIUS + loadout.passive_radius_flat

	var targets := _find_enemies_in_radius(player, radius)
	var bounces := 1 + maxi(loadout.bonus_lightning_bounces, 0)
	var struck_set: Dictionary[int, bool] = {}

	for enemy in targets:
		struck_set[enemy.get_instance_id()] = true
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc == null or hc.is_dead():
			continue

		var ctx := HitContext.create(player, &"perfect_dodge_lightning", &"lightning", &"lightning", 0)
		ctx.status_element = &"lightning"
		ctx.status_amount = 50.0

		hc.take_damage(strike_dmg, null)
		AudioManager.play_sfx_at(player, &"electric_strike", enemy.global_position)
		if fx_parent:
			ElectricStrike3D.spawn(fx_parent, enemy.global_position, {
				"sky_height": 7.5,
				"stroke_count": 1,
				"ring_radius": 1.9,
				"scorch_radius": 1.0,
				"spark_count": 18,
				"bolt_half_width": 0.09,
			}, p_time)
			DamageNumber3D.spawn(fx_parent, enemy.global_position + Vector3(0.0, 1.35, 0.0), hc.last_damage_taken, 1.35)

		ReactionResolver.resolve_hit(player, enemy, hc.last_damage_taken, ctx)

		# Chain bounces from struck targets to additional enemies (including beyond primary radius)
		if bounces > 0:
			var chain_targets := _find_chain_targets(player, enemy, 5.0, bounces, struck_set)
			if not chain_targets.is_empty():
				AudioManager.play_sfx_at(player, &"electric_chain", enemy.global_position)
				if fx_parent:
					ElectricImpact3D.spawn(fx_parent, enemy.global_position + Vector3(0.0, 1.0, 0.0), enemy, chain_targets, 1.1, p_time)
				var bounce_dmg := strike_dmg * 0.55
				var bounce_ctx := ctx.create_child(&"dodge_lightning_bounce", &"lightning", &"lightning")
				bounce_ctx.status_element = &"lightning"
				bounce_ctx.status_amount = 30.0
				for chained in chain_targets:
					var chc := chained.get_node_or_null(^"HealthComponent") as HealthComponent
					if chc and not chc.is_dead():
						chc.take_damage(bounce_dmg, null)
						if fx_parent:
							DamageNumber3D.spawn(fx_parent, chained.global_position + Vector3(0.0, 1.2, 0.0), chc.last_damage_taken, 1.05)
						ReactionResolver.resolve_hit(player, chained, chc.last_damage_taken, bounce_ctx)


static func _trigger_parry_shock_pulse(
		player: Node3D,
		loadout: CardLoadoutComponent,
		stacks: int
) -> void:
	var fx_parent := player.get_tree().current_scene if player.get_tree().current_scene else player.get_tree().root
	var w: Variant = player.get(&"weapon")
	var base_weapon: float = float(w.base_damage) if (w is WeaponData) else 18.0
	var dmg := loadout.get_effective_melee_damage(base_weapon) * (0.85 + 0.45 * float(stacks - 1))
	var radius := PARRY_SHOCK_RADIUS + loadout.passive_radius_flat

	var targets := _find_enemies_in_radius(player, radius)
	AudioManager.play_sfx(player, &"parry_shock_pulse")
	if fx_parent:
		PulseIndicator3D.spawn(fx_parent, player.global_position + Vector3(0.0, 0.9, 0.0), Color(1.4, 2.6, 4.0, 1.0), "SHOCK PULSE", radius * 0.5)
		ParryShockWave3D.spawn(fx_parent, player.global_position, radius, targets)

	for enemy in targets:
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc == null or hc.is_dead():
			continue
		var ctx := HitContext.create(player, &"parry_shock_pulse", &"area", &"lightning", 0)
		ctx.status_element = &"lightning"
		ctx.status_amount = 50.0
		hc.take_damage(dmg, null)
		if fx_parent:
			DamageNumber3D.spawn(fx_parent, enemy.global_position + Vector3(0.0, 1.3, 0.0), hc.last_damage_taken, 1.25)
		ReactionResolver.resolve_hit(player, enemy, hc.last_damage_taken, ctx)


static func _find_enemies_in_radius(origin_node: Node3D, radius: float) -> Array[Node3D]:
	var result: Array[Node3D] = []
	var origin := origin_node.global_position
	var max_sq := radius * radius
	for node in origin_node.get_tree().get_nodes_in_group(&"enemies"):
		if not (node is Node3D):
			continue
		var enemy := node as Node3D
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc and hc.is_dead():
			continue
		if origin.distance_squared_to(enemy.global_position) <= max_sq:
			result.append(enemy)
	return result


static func _find_chain_targets(
		player: Node3D,
		from_enemy: Node3D,
		radius: float,
		max_count: int,
		exclude_ids: Dictionary[int, bool]
) -> Array[Node3D]:
	var result: Array[Node3D] = []
	var origin := from_enemy.global_position
	var max_sq := radius * radius
	var candidates: Array[Dictionary] = []
	for node in player.get_tree().get_nodes_in_group(&"enemies"):
		if not (node is Node3D) or node == from_enemy:
			continue
		var enemy := node as Node3D
		if exclude_ids.has(enemy.get_instance_id()):
			continue
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc and hc.is_dead():
			continue
		var d_sq := origin.distance_squared_to(enemy.global_position)
		if d_sq <= max_sq:
			candidates.append({"node": enemy, "dist_sq": d_sq})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist_sq"]) < float(b["dist_sq"])
	)
	for i in mini(max_count, candidates.size()):
		result.append(candidates[i]["node"] as Node3D)
	return result
