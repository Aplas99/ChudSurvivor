class_name InfusionRegistry
extends RefCounted

## Spell Brigade-inspired per-ability 2-slot Dual Elemental Infusion registry.
## Supports 4 active elements (&"fire", &"frost", &"lightning", &"poison") on
## both the Sword and Auxiliary Weapons (1 Aura + 1 Projectile):
##   - Same + Same -> Elemental Mastery (Wildfire, Absolute Zero, Thunderstorm, Pandemic)
##   - Mix A + B   -> Compound Infusion (Plasma, Thermal Shock, Brimstone,
##                    Superconductor, Cryotoxin, Toxic Current)

const ALL_ELEMENTS: Array[StringName] = [&"fire", &"frost", &"lightning", &"poison"]
const MAX_SLOTS_PER_ABILITY := 2


static func resolve(elements: Array) -> Dictionary:
	var clean: Array[StringName] = []
	for e in elements:
		var sn := StringName(e)
		if ALL_ELEMENTS.has(sn) and clean.size() < MAX_SLOTS_PER_ABILITY:
			clean.append(sn)

	if clean.is_empty():
		return {
			"id": &"",
			"name": "Uninfused",
			"is_mastery": false,
			"is_compound": false,
			"primary": &"",
			"secondary": &"",
			"color": Color(0.75, 0.78, 0.85, 1.0),
			"summary": "Base physical / native behavior.",
		}

	if clean.size() == 1:
		var e := clean[0]
		return {
			"id": e,
			"name": _base_name(e),
			"is_mastery": false,
			"is_compound": false,
			"primary": e,
			"secondary": &"",
			"color": get_element_color(e),
			"summary": _base_summary(e),
		}

	var a := clean[0]
	var b := clean[1]
	if a == b:
		return _mastery_info(a)
	return _compound_info(a, b)


static func preview_with(existing_elements: Array, next_element: StringName) -> Dictionary:
	var combined: Array = existing_elements.duplicate()
	if combined.size() < MAX_SLOTS_PER_ABILITY:
		combined.append(next_element)
	else:
		combined[MAX_SLOTS_PER_ABILITY - 1] = next_element
	return resolve(combined)


static func get_element_color(element: StringName) -> Color:
	match element:
		&"fire":
			return Color(1.0, 0.44, 0.16, 1.0)
		&"frost":
			return Color(0.36, 0.84, 1.0, 1.0)
		&"lightning":
			return Color(0.55, 0.72, 1.0, 1.0)
		&"poison":
			return Color(0.42, 0.94, 0.36, 1.0)
	return Color(0.85, 0.85, 0.90, 1.0)


static func _base_name(e: StringName) -> String:
	match e:
		&"fire": return "Fire"
		&"frost": return "Frost"
		&"lightning": return "Lightning"
		&"poison": return "Poison"
	return "Physical"


static func _base_summary(e: StringName) -> String:
	match e:
		&"fire": return "Ignites enemies with Burn DoT."
		&"frost": return "Chills and Freezes enemies."
		&"lightning": return "Applies Shock and chains lightning."
		&"poison": return "Applies stacking Poison DoT."
	return ""


static func _mastery_info(e: StringName) -> Dictionary:
	match e:
		&"fire":
			return {
				"id": &"wildfire",
				"name": "Wildfire",
				"is_mastery": true,
				"is_compound": false,
				"primary": &"fire",
				"secondary": &"fire",
				"color": Color(1.0, 0.32, 0.10, 1.0),
				"summary": "MASTERY (Fire+Fire): Burn deals +60% DPS, crits with Crit stats & spreads wider.",
			}
		&"frost":
			return {
				"id": &"absolute_zero",
				"name": "Absolute Zero",
				"is_mastery": true,
				"is_compound": false,
				"primary": &"frost",
				"secondary": &"frost",
				"color": Color(0.48, 0.95, 1.0, 1.0),
				"summary": "MASTERY (Frost+Frost): +60% Chill buildup & icy nova burst on Frozen targets.",
			}
		&"lightning":
			return {
				"id": &"thunderstorm",
				"name": "Thunderstorm",
				"is_mastery": true,
				"is_compound": false,
				"primary": &"lightning",
				"secondary": &"lightning",
				"color": Color(0.62, 0.80, 1.0, 1.0),
				"summary": "MASTERY (Lightning+Lightning): +2 Chain Bounces & calls bonus sky lightning bolts.",
			}
		&"poison":
			return {
				"id": &"pandemic",
				"name": "Pandemic",
				"is_mastery": true,
				"is_compound": false,
				"primary": &"poison",
				"secondary": &"poison",
				"color": Color(0.32, 1.0, 0.38, 1.0),
				"summary": "MASTERY (Poison+Poison): +60% Poison DPS & immediately spreads toxins on hit.",
			}
	return resolve([e])


static func _compound_info(a: StringName, b: StringName) -> Dictionary:
	var pair := [String(a), String(b)]
	pair.sort()
	var key := "%s+%s" % [pair[0], pair[1]]
	match key:
		"fire+lightning":
			return {
				"id": &"plasma_infusion",
				"name": "Plasma",
				"is_mastery": false,
				"is_compound": true,
				"primary": a,
				"secondary": b,
				"color": Color(0.95, 0.44, 0.98, 1.0),
				"summary": "COMPOUND (Fire+Lightning): Ignites & shocks targets, detonating Plasma chains.",
			}
		"fire+frost":
			return {
				"id": &"thermal_shock",
				"name": "Thermal Shock",
				"is_mastery": false,
				"is_compound": true,
				"primary": a,
				"secondary": b,
				"color": Color(1.0, 0.68, 0.52, 1.0),
				"summary": "COMPOUND (Fire+Frost): Applies Burn + Chill and triggers temperature shockwaves.",
			}
		"fire+poison":
			return {
				"id": &"brimstone",
				"name": "Brimstone",
				"is_mastery": false,
				"is_compound": true,
				"primary": a,
				"secondary": b,
				"color": Color(0.92, 0.72, 0.16, 1.0),
				"summary": "COMPOUND (Fire+Poison): Applies Burn + Poison with corrosive splash damage.",
			}
		"frost+lightning":
			return {
				"id": &"superconductor",
				"name": "Superconductor",
				"is_mastery": false,
				"is_compound": true,
				"primary": a,
				"secondary": b,
				"color": Color(0.45, 0.90, 1.0, 1.0),
				"summary": "COMPOUND (Frost+Lightning): Chills & shocks; lightning chains +2 hops through chilled foes.",
			}
		"frost+poison":
			return {
				"id": &"cryotoxin",
				"name": "Cryotoxin",
				"is_mastery": false,
				"is_compound": true,
				"primary": a,
				"secondary": b,
				"color": Color(0.32, 0.96, 0.74, 1.0),
				"summary": "COMPOUND (Frost+Poison): Chills & poisons; hitting chilled foes spreads toxin.",
			}
		"lightning+poison":
			return {
				"id": &"toxic_current",
				"name": "Toxic Current",
				"is_mastery": false,
				"is_compound": true,
				"primary": a,
				"secondary": b,
				"color": Color(0.56, 0.98, 0.45, 1.0),
				"summary": "COMPOUND (Lightning+Poison): Lightning chains distribute Poison stacks across targets.",
			}
	return resolve([a])


## Applies dual/single elemental infusion effects when an infused ability lands a hit.
## Keeps trigger_depth bounded so secondary effects never recurse infinitely.
static func apply_infusion_on_hit(
		attacker: Node,
		target: Node,
		hit_damage: float,
		elements: Array,
		ctx: HitContext
) -> void:
	if target == null or not (target is Node3D) or elements.is_empty():
		return
	var target_3d := target as Node3D
	var info := resolve(elements)
	var id: StringName = info["id"]
	if id.is_empty():
		return

	var status := StatusEffectComponent.ensure(target_3d)
	var hc := target_3d.get_node_or_null(^"HealthComponent") as HealthComponent
	var fx_parent := target_3d.get_tree().current_scene if (target_3d.is_inside_tree() and target_3d.get_tree().current_scene) else (target_3d.get_tree().root if target_3d.is_inside_tree() else null)
	var loadout: Variant = attacker.get(&"cards") if attacker != null else null
	var bonus_bounces: int = int(loadout.bonus_lightning_bounces) if (loadout is CardLoadoutComponent) else 0
	var depth := ctx.trigger_depth if ctx != null else 0

	# Base single-element infusion status
	if not bool(info["is_mastery"]) and not bool(info["is_compound"]):
		match id:
			&"fire":
				status.apply_burn(1, 6.5, StatusEffectComponent.BURN_BASE_DURATION, attacker)
			&"frost":
				status.apply_chill(30.0)
			&"lightning":
				status.apply_shock(1)
				if depth < 1:
					_chain_lightning(attacker, target_3d, hit_damage * 0.35, 1 + bonus_bounces, false, fx_parent)
			&"poison":
				status.apply_poison(1, 7.0, StatusEffectComponent.POISON_BASE_DURATION, attacker)
		return

	# Mastery & Compound effects
	match id:
		&"wildfire":
			var burn_dps := 10.5
			if loadout is CardLoadoutComponent:
				var cl := loadout as CardLoadoutComponent
				if cl.crit_chance > 0.0:
					burn_dps *= cl.crit_damage_multiplier
			status.apply_burn(2, burn_dps, StatusEffectComponent.BURN_BASE_DURATION + 1.5, attacker)
			if depth < 1:
				_aoe_splash(attacker, target_3d, 3.4, hit_damage * 0.30, &"fire", 1.0, info["color"], fx_parent)

		&"absolute_zero":
			var froze := status.apply_chill(55.0, StatusEffectComponent.DEFAULT_FREEZE_DURATION + 1.0)
			if (froze or status.is_frozen()) and depth < 1:
				_aoe_splash(attacker, target_3d, 3.5, hit_damage * 0.45, &"frost", 35.0, info["color"], fx_parent)

		&"thunderstorm":
			status.apply_shock(2)
			if depth < 1:
				_chain_lightning(attacker, target_3d, hit_damage * 0.50, 3 + bonus_bounces, false, fx_parent)
				if fx_parent:
					ElectricStrike3D.spawn(fx_parent, target_3d.global_position, {
						"sky_height": 7.0,
						"stroke_count": 1,
						"ring_radius": 1.8,
						"scorch_radius": 0.9,
						"spark_count": 14,
						"bolt_half_width": 0.085,
					}, TimeScaleComponent.find(attacker))

		&"pandemic":
			status.apply_poison(2, 11.5, StatusEffectComponent.POISON_BASE_DURATION + 1.5, attacker)
			if depth < 1:
				_aoe_splash(attacker, target_3d, 3.6, hit_damage * 0.28, &"poison", 1.0, info["color"], fx_parent)

		&"plasma_infusion":
			status.apply_burn(1, 7.5, StatusEffectComponent.BURN_BASE_DURATION, attacker)
			status.apply_shock(1)
			if depth < 1:
				var plasma_ctx := HitContext.create(attacker, &"plasma_infusion", &"lightning", &"lightning", depth + 1)
				plasma_ctx.status_element = &"lightning"
				plasma_ctx.status_amount = 30.0
				ReactionResolver.resolve_hit(attacker, target_3d, hit_damage * 0.75, plasma_ctx)

		&"thermal_shock":
			status.apply_burn(1, 7.0, StatusEffectComponent.BURN_BASE_DURATION, attacker)
			status.apply_chill(35.0)
			if depth < 1:
				_aoe_splash(attacker, target_3d, 3.8, hit_damage * 0.48, &"fire", 1.0, info["color"], fx_parent)
				if fx_parent:
					PulseIndicator3D.spawn(fx_parent, target_3d.global_position + Vector3(0.0, 1.15, 0.0), info["color"], "THERMAL!", 1.45)

		&"brimstone":
			status.apply_burn(1, 7.0, StatusEffectComponent.BURN_BASE_DURATION, attacker)
			status.apply_poison(1, 8.0, StatusEffectComponent.POISON_BASE_DURATION, attacker)
			if depth < 1:
				_aoe_splash(attacker, target_3d, 3.6, hit_damage * 0.40, &"poison", 1.0, info["color"], fx_parent)

		&"superconductor":
			status.apply_chill(32.0)
			status.apply_shock(1)
			var extra_hops := 2 if (status.chill > 0.0 or status.is_frozen()) else 1
			if depth < 1:
				_chain_lightning(attacker, target_3d, hit_damage * 0.42, extra_hops + bonus_bounces, false, fx_parent)

		&"cryotoxin":
			status.apply_chill(32.0)
			status.apply_poison(2, 8.0, StatusEffectComponent.POISON_BASE_DURATION, attacker)
			if (status.chill >= 30.0 or status.is_frozen()) and depth < 1:
				_aoe_splash(attacker, target_3d, 3.5, hit_damage * 0.30, &"poison", 1.0, info["color"], fx_parent)

		&"toxic_current":
			status.apply_shock(1)
			status.apply_poison(1, 8.0, StatusEffectComponent.POISON_BASE_DURATION, attacker)
			if depth < 1:
				_chain_lightning(attacker, target_3d, hit_damage * 0.38, 2 + bonus_bounces, true, fx_parent)

	if hc and not hc.is_dead() and (bool(info["is_mastery"]) or bool(info["is_compound"])):
		# Subtle bonus elemental hit feedback on target
		pass


static func _chain_lightning(
		attacker: Node,
		origin_enemy: Node3D,
		dmg: float,
		hops: int,
		spread_poison: bool,
		fx_parent: Node
) -> void:
	if hops <= 0 or not origin_enemy.is_inside_tree():
		return
	var targets := _find_nearby(origin_enemy, 4.8, hops)
	if targets.is_empty():
		return
	if fx_parent:
		ElectricImpact3D.spawn(fx_parent, origin_enemy.global_position + Vector3(0.0, 1.0, 0.0), origin_enemy, targets, 1.05, TimeScaleComponent.find(attacker))
	for enemy in targets:
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc == null or hc.is_dead():
			continue
		hc.take_damage(maxf(dmg, 3.0), null)
		var st := StatusEffectComponent.ensure(enemy)
		st.apply_shock(1)
		if spread_poison:
			st.apply_poison(1, 7.5, StatusEffectComponent.POISON_BASE_DURATION, attacker)
		if fx_parent:
			DamageNumber3D.spawn(fx_parent, enemy.global_position + Vector3(0.0, 1.25, 0.0), hc.last_damage_taken, 1.0)


static func _aoe_splash(
		attacker: Node,
		origin_enemy: Node3D,
		radius: float,
		dmg: float,
		status_elem: StringName,
		status_amt: float,
		tint: Color,
		fx_parent: Node
) -> void:
	if not origin_enemy.is_inside_tree():
		return
	var targets := _find_nearby(origin_enemy, radius, 6)
	for enemy in targets:
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc == null or hc.is_dead():
			continue
		hc.take_damage(maxf(dmg, 3.0), null)
		var st := StatusEffectComponent.ensure(enemy)
		match status_elem:
			&"fire": st.apply_burn(maxi(1, roundi(status_amt)), 6.5, StatusEffectComponent.BURN_BASE_DURATION, attacker)
			&"frost": st.apply_chill(status_amt)
			&"poison": st.apply_poison(maxi(1, roundi(status_amt)), 7.0, StatusEffectComponent.POISON_BASE_DURATION, attacker)
		if fx_parent:
			HitSpark3D.spawn(fx_parent, enemy.global_position + Vector3(0.0, 1.0, 0.0), (enemy.global_position - origin_enemy.global_position).normalized(), 0.9, tint)
			DamageNumber3D.spawn(fx_parent, enemy.global_position + Vector3(0.0, 1.25, 0.0), hc.last_damage_taken, 1.0)


static func _find_nearby(origin_node: Node3D, radius: float, max_count: int) -> Array[Node3D]:
	var result: Array[Node3D] = []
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
