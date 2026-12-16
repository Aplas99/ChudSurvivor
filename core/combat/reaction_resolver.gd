class_name ReactionResolver
extends RefCounted

## Deterministic elemental reaction engine for Chud Survivor.
## Enforces finite trigger depth (`MAX_TRIGGER_DEPTH`) and per-target cooldowns
## to prevent infinite recursion while keeping player stats completely uncapped.
##
## Phase 2 Prototype Reactions:
##   - SHATTER (Heavy Physical / Finisher vs. Frozen):
##       Consumes Freeze, deals burst damage to target, and fires radial ice
##       shards scaled by `bonus_projectiles`.
##   - PLASMA (Lightning hit / Electric Finisher vs. Burning):
##       Consumes Burn stack(s), detonates an AoE electrical blast, and chains
##       to nearby enemies scaled by `bonus_lightning_bounces`.

const MAX_TRIGGER_DEPTH := 2
const SHATTER_BONUS_MULT := 1.75
const SHATTER_SHARD_RADIUS := 4.2
const SHATTER_SHARD_DAMAGE_MULT := 0.65
const PLASMA_BONUS_MULT := 1.35
const PLASMA_RADIUS := 4.0
const PLASMA_CHAIN_DAMAGE_MULT := 0.70
const REACTION_COOLDOWN_USEC := 120_000

const SHATTER_COLOR := Color(1.2, 2.8, 3.8, 1.0)
const PLASMA_COLOR := Color(3.4, 1.4, 3.6, 1.0)

static var _target_cooldowns: Dictionary[String, int] = {}


## Evaluates elemental reactions against the target's pre-hit status snapshot,
## then applies any incoming status buildup from `ctx`.
## Returns an Array[StringName] of reaction IDs triggered (e.g., [&"shatter"], [&"plasma"]).
static func resolve_hit(
		attacker: Node,
		target: Node,
		hit_damage: float,
		ctx: HitContext
) -> Array[StringName]:
	var triggered: Array[StringName] = []
	if target == null or ctx == null or not (target is Node3D):
		return triggered

	var status := StatusEffectComponent.ensure(target)
	var snapshot := status.get_snapshot()

	if ctx.trigger_depth < MAX_TRIGGER_DEPTH:
		# 1. SHATTER: Heavy Physical / Finisher vs. Frozen
		var can_shatter := bool(snapshot.get("frozen", false)) \
			and ctx.is_heavy_finisher and _can_react(target, &"shatter")
		if can_shatter and status.consume_freeze():
			_mark_reacted(target, &"shatter")
			_execute_shatter(attacker, target as Node3D, hit_damage, ctx)
			triggered.append(&"shatter")

		# 2. PLASMA: Lightning hit (or Shock-tagged finisher) vs. Burning
		var is_lightning_trigger := ctx.element == &"lightning" or ctx.status_element == &"lightning"
		var can_plasma := bool(snapshot.get("burning", false)) and is_lightning_trigger and _can_react(target, &"plasma")
		if can_plasma and status.consume_burn(1) > 0:
			_mark_reacted(target, &"plasma")
			_execute_plasma(attacker, target as Node3D, hit_damage, ctx)
			triggered.append(&"plasma")

	# Apply incoming status buildup after evaluating pre-hit reactions
	_apply_status_from_context(attacker, status, ctx)
	return triggered


static func _apply_status_from_context(attacker: Node, status: StatusEffectComponent, ctx: HitContext) -> void:
	var elem := ctx.status_element if not ctx.status_element.is_empty() else ctx.element
	var amount := ctx.status_amount
	if amount <= 0.0:
		return
	match elem:
		&"frost":
			status.apply_chill(amount)
		&"fire":
			status.apply_burn(maxi(1, roundi(amount)), 6.0, StatusEffectComponent.BURN_BASE_DURATION, attacker)
		&"poison":
			status.apply_poison(maxi(1, roundi(amount)), 7.0, StatusEffectComponent.POISON_BASE_DURATION, attacker)
		&"lightning":
			status.apply_shock(maxi(1, roundi(amount / 25.0)))


static func _execute_shatter(attacker: Node, target: Node3D, hit_damage: float, ctx: HitContext) -> void:
	var loadout := _get_loadout(attacker)
	var bonus_proj := loadout.bonus_projectiles if loadout else 0
	var burst_dmg := maxf(hit_damage * SHATTER_BONUS_MULT, 12.0)

	# Bonus burst directly on the shattered target (if still alive)
	var hc := target.get_node_or_null(^"HealthComponent") as HealthComponent
	if hc and not hc.is_dead():
		hc.take_damage(burst_dmg, null)
		_record_reaction(loadout, &"shatter", hc.last_damage_taken)
	else:
		_record_reaction(loadout, &"shatter", burst_dmg)

	var shard_count := 4 + maxi(bonus_proj, 0)
	var nearby := _find_nearby_enemies(target, SHATTER_SHARD_RADIUS, shard_count)
	var fx_parent := _fx_parent(target)
	AudioManager.play_sfx_at(target, &"reaction_shatter", target.global_position)
	if fx_parent:
		PulseIndicator3D.spawn(fx_parent, target.global_position + Vector3(0.0, 1.25, 0.0), SHATTER_COLOR, "SHATTER!", 1.8)
		DamageNumber3D.spawn(fx_parent, target.global_position + Vector3(0.0, 1.5, 0.0), burst_dmg, 1.55)
		ShatterBurst3D.spawn(fx_parent, target.global_position + Vector3(0.0, 0.95, 0.0), nearby, target.global_position.y)

	# Radial ice shards hit up to (4 + bonus_projectiles) nearby enemies.
	# Shards have depth + 1 and are NOT heavy finishers so they cannot recurse Shatter.
	var shard_dmg := maxf(hit_damage * SHATTER_SHARD_DAMAGE_MULT, 8.0)
	var shard_ctx := ctx.create_child(&"shatter_shard", &"shard", &"frost")
	shard_ctx.status_element = &"frost"
	shard_ctx.status_amount = 35.0
	shard_ctx.is_heavy_finisher = false

	for enemy in nearby:
		var ehc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if ehc == null or ehc.is_dead():
			continue
		ehc.take_damage(shard_dmg, null)
		_record_reaction(loadout, &"shatter_shard", ehc.last_damage_taken)
		if fx_parent:
			var dir := (enemy.global_position - target.global_position).normalized()
			HitSpark3D.spawn(fx_parent, enemy.global_position + Vector3(0.0, 1.0, 0.0), dir, 1.1, SHATTER_COLOR)
			DamageNumber3D.spawn(fx_parent, enemy.global_position + Vector3(0.0, 1.2, 0.0), ehc.last_damage_taken, 1.1)
		var est := StatusEffectComponent.ensure(enemy)
		est.apply_chill(35.0)


static func _execute_plasma(attacker: Node, target: Node3D, hit_damage: float, ctx: HitContext) -> void:
	var loadout := _get_loadout(attacker)
	var bonus_bounces := loadout.bonus_lightning_bounces if loadout else 0
	var burst_dmg := maxf(hit_damage * PLASMA_BONUS_MULT, 14.0)

	var hc := target.get_node_or_null(^"HealthComponent") as HealthComponent
	if hc and not hc.is_dead():
		hc.take_damage(burst_dmg, null)
		_record_reaction(loadout, &"plasma", hc.last_damage_taken)
	else:
		_record_reaction(loadout, &"plasma", burst_dmg)

	var chain_count := 2 + maxi(bonus_bounces, 0)
	var nearby := _find_nearby_enemies(target, PLASMA_RADIUS, chain_count)
	var fx_parent := _fx_parent(target)
	AudioManager.play_sfx_at(target, &"reaction_plasma", target.global_position)
	if fx_parent:
		PulseIndicator3D.spawn(fx_parent, target.global_position + Vector3(0.0, 1.25, 0.0), PLASMA_COLOR, "PLASMA!", 1.85)
		DamageNumber3D.spawn(fx_parent, target.global_position + Vector3(0.0, 1.5, 0.0), burst_dmg, 1.55)
		PlasmaBlast3D.spawn(fx_parent, target.global_position + Vector3(0.0, 1.0, 0.0), target, nearby, target.global_position.y, TimeScaleComponent.find(attacker))

	var chain_dmg := maxf(hit_damage * PLASMA_CHAIN_DAMAGE_MULT, 8.0)
	var chain_ctx := ctx.create_child(&"plasma_chain", &"reaction", &"lightning")
	chain_ctx.status_element = &"lightning"
	chain_ctx.status_amount = 25.0

	for enemy in nearby:
		var ehc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if ehc == null or ehc.is_dead():
			continue
		ehc.take_damage(chain_dmg, null)
		_record_reaction(loadout, &"plasma_chain", ehc.last_damage_taken)
		if fx_parent:
			DamageNumber3D.spawn(fx_parent, enemy.global_position + Vector3(0.0, 1.25, 0.0), ehc.last_damage_taken, 1.15)
		var est := StatusEffectComponent.ensure(enemy)
		est.apply_shock(1)


static func _can_react(target: Node, kind: StringName) -> bool:
	var key := "%d:%s" % [target.get_instance_id(), String(kind)]
	var until := int(_target_cooldowns.get(key, 0))
	return Time.get_ticks_usec() >= until


static func _mark_reacted(target: Node, kind: StringName) -> void:
	var key := "%d:%s" % [target.get_instance_id(), String(kind)]
	_target_cooldowns[key] = Time.get_ticks_usec() + REACTION_COOLDOWN_USEC


static func _find_nearby_enemies(origin_node: Node3D, radius: float, max_count: int) -> Array[Node3D]:
	var result: Array[Node3D] = []
	if origin_node == null or not origin_node.is_inside_tree() or max_count <= 0:
		return result
	var origin := origin_node.global_position
	var max_sq := radius * radius
	var candidates: Array[Dictionary] = []
	for node in origin_node.get_tree().get_nodes_in_group(&"enemies"):
		if node == origin_node or not (node is Node3D):
			continue
		var enemy := node as Node3D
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


static func _get_loadout(attacker: Node) -> CardLoadoutComponent:
	if attacker is Player3D:
		return (attacker as Player3D).cards
	return null


static func _record_reaction(loadout: CardLoadoutComponent, kind: StringName, dmg: float) -> void:
	if loadout == null:
		return
	loadout.record_reaction(kind, dmg)


static func _fx_parent(node: Node) -> Node:
	if node == null or not node.is_inside_tree():
		return null
	return node.get_tree().current_scene if node.get_tree().current_scene else node.get_tree().root
