class_name CardLoadoutComponent
extends Node

## Manages the player's collected buff cards, aggregates all stat modifiers
## (additive Armor -> hyperbolic DR, multiplicative % DR, offense, utility),
## and dispatches Red card game-breaking hooks.

signal card_added(card: CardData, total_stacks: int)
signal stats_updated
signal ability_infused(ability_id: StringName, element: StringName, combo_info: Dictionary)
signal infusion_milestone_reached(ability_id: StringName, slot_index: int)

@export var health: HealthComponent
@export var mana: ManaComponent
@export var experience: ExperienceComponent

## Ordered history of every card picked this run.
var collected_cards: Array[CardData] = []
## Stack counts keyed by card id (or snake_case title).
var card_stacks: Dictionary[StringName, int] = {}
## Stack counts of active Red special_effect_id hooks.
var red_effects: Dictionary[StringName, int] = {}
## Stack counts of active all-rarity trigger_effect_id hooks.
var trigger_effects: Dictionary[StringName, int] = {}
## Active passive ability levels unlocked/upgraded by cards.
var passive_levels: Dictionary[StringName, int] = {}
## Per-ability 2-slot elemental infusions keyed by ability ID
## (&"sword", &"burn_aura", &"frost_orbit", &"arcane_volley") -> Array[StringName].
var ability_infusions: Dictionary[StringName, Array] = {}
## Unlocked Combo 3 finisher stacks keyed by finisher ID (e.g. &"lightning_strike", &"frost_nova", &"flame_slam", &"venom_rend").
var unlocked_finishers: Dictionary[StringName, int] = {}
## Unlocked attack elements granted by Legendary elemental cards (e.g. &"lightning", &"fire", &"frost", &"poison").
var unlocked_elements: Dictionary[StringName, bool] = {}
## Active weapon infusion element (empty = baseline Physical).
var weapon_infusion: StringName = &""
## Active swappable Combo 3 Finisher ID (derived automatically from weapon_infusion,
## or explicit finisher_grant_id fallback). Empty = baseline heavy Physical cleave.
var combo_finisher_id: StringName = &""

# Base values captured on _ready() before any card modifiers apply.
var _base_max_health: float = 100.0
var _base_armor: float = 0.0
var _base_hp_regen_percent: float = 0.0
var _base_max_mana: float = 50.0
var _base_mana_regen: float = 1.3
var _base_move_speed: float = 5.5
var _base_captured: bool = false

# Derived combat stats read by Player3D & HUD.
var melee_damage_flat: float = 0.0
var melee_damage_multiplier: float = 1.0
var attack_speed_multiplier: float = 1.0
var crit_chance: float = 0.0
var crit_damage_multiplier: float = 1.5
var knockback_multiplier: float = 1.0
var lifesteal_percent: float = 0.0

var bonus_armor: float = 0.0
var damage_reduction_multiplier: float = 1.0
var bonus_max_health: float = 0.0
var max_health_multiplier: float = 1.0
var hp_regen_percent: float = 0.0

var bonus_max_mana: float = 0.0
var bonus_mana_regen: float = 0.0
var mana_regen_multiplier: float = 1.0
var move_speed_multiplier: float = 1.0
var xp_gain_multiplier: float = 1.0

# Uncapped multi-hit, spread, passive, Bullet Time, and exponential power scaling stats.
var level_power_multiplier: float = 1.0
var card_more_damage_multiplier: float = 1.0
var exponential_damage_multiplier: float = 1.0
var bonus_projectiles: int = 0
var bonus_lightning_bounces: int = 0
var dot_spread_radius: float = 0.0
var dot_spread_targets: int = 0
var perfect_dodge_window_bonus: float = 0.0
var bullet_time_duration_bonus: float = 0.0
var passive_power_multiplier: float = 1.0
var passive_radius_flat: float = 0.0

# Rule-breaking flags toggled by RedCardEffects.
var force_zero_armor: bool = false
var zero_dodge_cooldown: bool = false
var dodge_cancels_any_frame: bool = false
var full_dodge_iframes: bool = false
var zero_sword_dash_cooldown: bool = false
var free_sword_dash: bool = false

# Run telemetry for elemental reactions.
var shatter_count: int = 0
var plasma_count: int = 0
var reaction_damage_total: float = 0.0

# PRD smoother for fractional crit rolls (eliminates early crit dry streaks).
var _crit_prd: PityRoll = PityRoll.new()


func _ready() -> void:
	_capture_base_stats()
	if experience:
		if not experience.leveled_up.is_connected(_on_level_changed):
			experience.leveled_up.connect(_on_level_changed)
		if not experience.xp_changed.is_connected(_on_xp_changed):
			experience.xp_changed.connect(_on_xp_changed)
	recalculate_stats(false)


func _on_level_changed(_new_level: int) -> void:
	recalculate_stats(false)


func _on_xp_changed(_cur: float, _next: float, _lvl: int) -> void:
	var expected := CombatScaling.get_player_power_multiplier(experience.level if experience else 1)
	if not is_equal_approx(expected, level_power_multiplier):
		recalculate_stats(false)


func add_card(card: CardData) -> void:
	if card == null:
		return
	collected_cards.append(card)
	var key := _card_key(card)
	var next_stacks := int(card_stacks.get(key, 0)) + 1
	card_stacks[key] = next_stacks
	if not card.special_effect_id.is_empty():
		red_effects[card.special_effect_id] = int(red_effects.get(card.special_effect_id, 0)) + 1
	if not card.trigger_effect_id.is_empty():
		trigger_effects[card.trigger_effect_id] = int(trigger_effects.get(card.trigger_effect_id, 0)) + 1
	var milestone_ability: StringName = &""
	var milestone_slot: int = 0
	if not card.passive_grant_id.is_empty():
		var new_lvl := int(passive_levels.get(card.passive_grant_id, 0)) + 1
		passive_levels[card.passive_grant_id] = new_lvl
		var cur_inf: Array = ability_infusions.get(card.passive_grant_id, [])
		if new_lvl == 3 and cur_inf.size() < 1:
			milestone_ability = card.passive_grant_id
			milestone_slot = 1
		elif new_lvl == 6 and cur_inf.size() < 2:
			milestone_ability = card.passive_grant_id
			milestone_slot = 2
	if not card.infusion_element.is_empty():
		unlocked_elements[card.infusion_element] = true
		add_ability_infusion(&"sword", card.infusion_element, false)
		var derived_fin := ComboFinisherRegistry.get_finisher_for_element(card.infusion_element)
		if not derived_fin.is_empty():
			unlocked_finishers[derived_fin] = int(unlocked_finishers.get(derived_fin, 0)) + 1
	if not card.finisher_grant_id.is_empty():
		unlocked_finishers[card.finisher_grant_id] = int(unlocked_finishers.get(card.finisher_grant_id, 0)) + 1
		combo_finisher_id = card.finisher_grant_id

	recalculate_stats(true)
	card_added.emit(card, next_stacks)
	if not milestone_ability.is_empty():
		infusion_milestone_reached.emit(milestone_ability, milestone_slot)


func get_card_stacks(card: CardData) -> int:
	if card == null:
		return 0
	return int(card_stacks.get(_card_key(card), 0))


func has_red_effect(effect_id: StringName) -> bool:
	return int(red_effects.get(effect_id, 0)) > 0


func get_red_effect_stacks(effect_id: StringName) -> int:
	return int(red_effects.get(effect_id, 0))


func has_trigger_effect(effect_id: StringName) -> bool:
	return int(trigger_effects.get(effect_id, 0)) > 0


func get_trigger_effect_stacks(effect_id: StringName) -> int:
	return int(trigger_effects.get(effect_id, 0))


func has_passive(passive_id: StringName) -> bool:
	return int(passive_levels.get(passive_id, 0)) > 0


func has_element(element: StringName) -> bool:
	return unlocked_elements.has(element)


## Adds an elemental infusion to a specific ability (&"sword", &"burn_aura",
## &"frost_orbit", &"arcane_volley") up to 2 slots (Mastery or Compound).
func add_ability_infusion(ability_id: StringName, element: StringName, emit_update: bool = true) -> Dictionary:
	if ability_id.is_empty() or not InfusionRegistry.ALL_ELEMENTS.has(element):
		return InfusionRegistry.resolve([])
	var list: Array = ability_infusions.get(ability_id, []).duplicate()
	if list.size() < InfusionRegistry.MAX_SLOTS_PER_ABILITY:
		list.append(element)
	else:
		list[InfusionRegistry.MAX_SLOTS_PER_ABILITY - 1] = element
	ability_infusions[ability_id] = list
	unlocked_elements[element] = true
	var info := InfusionRegistry.resolve(list)
	ability_infused.emit(ability_id, element, info)
	if emit_update:
		stats_updated.emit()
	return info


func get_ability_infusions(ability_id: StringName) -> Array:
	return ability_infusions.get(ability_id, [])


func get_ability_infusion_info(ability_id: StringName) -> Dictionary:
	return InfusionRegistry.resolve(get_ability_infusions(ability_id))


func export_infusions() -> Dictionary:
	var out: Dictionary = {}
	for k in ability_infusions:
		out[k] = ability_infusions[k].duplicate()
	return out


func import_infusions(saved: Dictionary) -> void:
	ability_infusions.clear()
	for k in saved:
		var arr: Array = []
		for e in saved[k]:
			arr.append(StringName(e))
		ability_infusions[StringName(k)] = arr
		for e in arr:
			unlocked_elements[e] = true
	stats_updated.emit()


func get_effective_combo_finisher_id() -> StringName:
	if not weapon_infusion.is_empty():
		var derived := ComboFinisherRegistry.get_finisher_for_element(weapon_infusion)
		if not derived.is_empty():
			return derived
	return combo_finisher_id


func has_combo3_finisher(finisher_id: StringName) -> bool:
	return int(unlocked_finishers.get(finisher_id, 0)) > 0


func get_combo3_finisher_stacks(finisher_id: StringName) -> int:
	return int(unlocked_finishers.get(finisher_id, 0))


func record_reaction(kind: StringName, damage: float) -> void:
	reaction_damage_total += maxf(damage, 0.0)
	if kind == &"shatter":
		shatter_count += 1
	elif kind == &"plasma":
		plasma_count += 1


func recalculate_stats(heal_hp_gain: bool = true) -> void:
	_capture_base_stats()

	melee_damage_flat = 0.0
	melee_damage_multiplier = 1.0
	attack_speed_multiplier = 1.0
	crit_chance = 0.0
	crit_damage_multiplier = 1.5
	knockback_multiplier = 1.0
	lifesteal_percent = 0.0

	bonus_armor = 0.0
	damage_reduction_multiplier = 1.0
	bonus_max_health = 0.0
	max_health_multiplier = 1.0
	hp_regen_percent = 0.0

	bonus_max_mana = 0.0
	bonus_mana_regen = 0.0
	mana_regen_multiplier = 1.0
	move_speed_multiplier = 1.0
	xp_gain_multiplier = 1.0

	level_power_multiplier = CombatScaling.get_player_power_multiplier(experience.level if experience else 1)
	card_more_damage_multiplier = 1.0
	bonus_projectiles = 0
	bonus_lightning_bounces = 0
	dot_spread_radius = 0.0
	dot_spread_targets = 0
	perfect_dodge_window_bonus = 0.0
	bullet_time_duration_bonus = 0.0
	passive_power_multiplier = 1.0
	passive_radius_flat = 0.0
	weapon_infusion = &""
	combo_finisher_id = &""
	unlocked_elements.clear()

	force_zero_armor = false
	zero_dodge_cooldown = false
	dodge_cancels_any_frame = false
	full_dodge_iframes = false
	zero_sword_dash_cooldown = false
	free_sword_dash = false

	for card in collected_cards:
		if card == null:
			continue
		melee_damage_flat += card.melee_damage_flat
		melee_damage_multiplier += card.melee_damage_percent
		attack_speed_multiplier += card.attack_speed_percent
		crit_chance += card.crit_chance
		crit_damage_multiplier += card.crit_damage_percent
		knockback_multiplier += card.knockback_percent
		lifesteal_percent += card.lifesteal_percent

		bonus_armor += card.armor
		if card.damage_reduction_percent > 0.0:
			damage_reduction_multiplier *= maxf(1.0 - card.damage_reduction_percent, 0.0)
		bonus_max_health += card.max_health_flat
		hp_regen_percent += card.hp_regen_percent

		bonus_max_mana += card.max_mana_flat
		bonus_mana_regen += card.mana_regen_flat
		mana_regen_multiplier += card.mana_regen_percent
		move_speed_multiplier += card.move_speed_percent
		xp_gain_multiplier += card.xp_gain_percent

		if card.damage_more_multiplier > 0.0:
			card_more_damage_multiplier *= card.damage_more_multiplier
		bonus_projectiles += card.bonus_projectiles
		bonus_lightning_bounces += card.bonus_lightning_bounces
		dot_spread_radius += card.dot_spread_radius
		dot_spread_targets += card.dot_spread_targets
		perfect_dodge_window_bonus += card.perfect_dodge_window_bonus
		bullet_time_duration_bonus += card.bullet_time_duration_bonus
		passive_power_multiplier += card.passive_power_percent
		passive_radius_flat += card.passive_radius_flat
		if not card.infusion_element.is_empty():
			weapon_infusion = card.infusion_element
			unlocked_elements[card.infusion_element] = true
			var elem_fin := ComboFinisherRegistry.get_finisher_for_element(card.infusion_element)
			if not elem_fin.is_empty():
				combo_finisher_id = elem_fin
		if not card.finisher_grant_id.is_empty():
			combo_finisher_id = card.finisher_grant_id

	# Apply persistent Dungeon Relic modifiers (Megabonk/RoR2 layer).
	var parent_node := get_parent()
	var relics := parent_node.get_node_or_null(^"RelicLoadout") as RelicLoadoutComponent if parent_node else null
	if relics:
		bonus_projectiles += relics.bonus_projectiles
		bonus_lightning_bounces += relics.bonus_lightning_bounces
		max_health_multiplier *= relics.max_health_multiplier
		var total_armor := 0.0 if force_zero_armor else (_base_armor + bonus_armor)
		melee_damage_multiplier += relics.get_armor_damage_bonus(total_armor)

	# Apply Red-card rule-breaking overrides last.
	RedCardEffects.modify_final_stats(self)

	exponential_damage_multiplier = maxf(level_power_multiplier * card_more_damage_multiplier, 0.1)

	# Keep only non-negative/lower safety floors — no upper stat caps.
	melee_damage_multiplier = maxf(melee_damage_multiplier, 0.1)
	attack_speed_multiplier = maxf(attack_speed_multiplier, 0.1)
	crit_chance = maxf(crit_chance, 0.0)
	crit_damage_multiplier = maxf(crit_damage_multiplier, 1.0)
	knockback_multiplier = maxf(knockback_multiplier, 0.1)
	lifesteal_percent = maxf(lifesteal_percent, 0.0)
	hp_regen_percent = maxf(hp_regen_percent, 0.0)
	mana_regen_multiplier = maxf(mana_regen_multiplier, 0.1)
	move_speed_multiplier = maxf(move_speed_multiplier, 0.1)
	xp_gain_multiplier = maxf(xp_gain_multiplier, 0.1)
	bonus_projectiles = maxi(bonus_projectiles, 0)
	bonus_lightning_bounces = maxi(bonus_lightning_bounces, 0)
	dot_spread_radius = maxf(dot_spread_radius, 0.0)
	dot_spread_targets = maxi(dot_spread_targets, 0)
	perfect_dodge_window_bonus = maxf(perfect_dodge_window_bonus, 0.0)
	bullet_time_duration_bonus = maxf(bullet_time_duration_bonus, 0.0)
	passive_power_multiplier = maxf(passive_power_multiplier, 0.1)
	passive_radius_flat = maxf(passive_radius_flat, 0.0)

	_push_to_components(heal_hp_gain)
	stats_updated.emit()


## Computes melee hit damage including flat bonus, additive % bonus,
## exponential power/MORE multipliers, and exponentially compounding over-crit tiers.
## Crit chance above 100% guarantees crits and rolls for multi-tier over-crits
## using flat-increment PRD smoothing on the fractional remainder.
## Returns {"damage": float, "is_crit": bool, "crit_tiers": int}.
func roll_melee_hit(base_damage: float, attack_multiplier: float = 1.0, rng: RandomNumberGenerator = null) -> Dictionary:
	var dmg := (base_damage + melee_damage_flat) * attack_multiplier * melee_damage_multiplier * exponential_damage_multiplier
	var crit_tiers := 0
	if crit_chance > 0.0:
		crit_tiers = int(floor(crit_chance))
		var remainder := crit_chance - float(crit_tiers)
		if remainder > 0.0 and _crit_prd.roll_prd(remainder, rng):
			crit_tiers += 1
	if crit_tiers > 0:
		dmg *= pow(maxf(crit_damage_multiplier, 1.0), float(crit_tiers))
	return {
		"damage": maxf(dmg, 1.0),
		"is_crit": crit_tiers > 0,
		"crit_tiers": crit_tiers,
	}


func get_effective_melee_damage(base_damage: float = 12.0) -> float:
	return maxf((base_damage + melee_damage_flat) * melee_damage_multiplier * exponential_damage_multiplier, 1.0)


func get_effective_passive_power() -> float:
	return maxf(passive_power_multiplier * exponential_damage_multiplier, 0.1)


func get_multiplicative_dr_percent() -> float:
	return (1.0 - maxf(damage_reduction_multiplier, 0.0)) * 100.0


func get_effective_move_speed() -> float:
	_capture_base_stats()
	return _base_move_speed * move_speed_multiplier


func notify_attack_hit(player: Player3D, target: Node, damage_dealt: float) -> void:
	if lifesteal_percent > 0.0 and health and damage_dealt > 0.0:
		health.heal(damage_dealt * lifesteal_percent)
	CardTriggerDispatcher.on_attack_hit(player, self, target, damage_dealt)
	RedCardEffects.on_attack_hit(player, self, target, damage_dealt)


func notify_player_hurt(player: Player3D, damage_taken: float, from_hitbox: HitboxComponent) -> void:
	RedCardEffects.on_player_hurt(player, self, damage_taken, from_hitbox)


func notify_parry(player: Player3D, from_hitbox: HitboxComponent) -> void:
	var relics := get_parent().get_node_or_null(^"RelicLoadout") as RelicLoadoutComponent if get_parent() else null
	if relics:
		relics.notify_parry()
	CardTriggerDispatcher.on_parry(player, self, from_hitbox)
	RedCardEffects.on_parry(player, self, from_hitbox)


func notify_perfect_dodge(player: Player3D, from_hitbox: HitboxComponent) -> void:
	CardTriggerDispatcher.on_perfect_dodge(player, self, from_hitbox)
	RedCardEffects.on_perfect_dodge(player, self, from_hitbox)


func notify_enemy_killed(player: Player3D, enemy: Node) -> void:
	CardTriggerDispatcher.on_enemy_killed(player, self, enemy)
	RedCardEffects.on_enemy_killed(player, self, enemy)


func export_cards() -> Array[CardData]:
	return collected_cards.duplicate()


func import_cards(cards: Array[CardData]) -> void:
	collected_cards.clear()
	card_stacks.clear()
	red_effects.clear()
	trigger_effects.clear()
	passive_levels.clear()
	unlocked_finishers.clear()
	unlocked_elements.clear()
	ability_infusions.erase(&"sword")
	for card in cards:
		if card == null:
			continue
		collected_cards.append(card)
		var key := _card_key(card)
		card_stacks[key] = int(card_stacks.get(key, 0)) + 1
		if not card.special_effect_id.is_empty():
			red_effects[card.special_effect_id] = int(red_effects.get(card.special_effect_id, 0)) + 1
		if not card.trigger_effect_id.is_empty():
			trigger_effects[card.trigger_effect_id] = int(trigger_effects.get(card.trigger_effect_id, 0)) + 1
		if not card.passive_grant_id.is_empty():
			passive_levels[card.passive_grant_id] = int(passive_levels.get(card.passive_grant_id, 0)) + 1
		if not card.infusion_element.is_empty():
			unlocked_elements[card.infusion_element] = true
			add_ability_infusion(&"sword", card.infusion_element, false)
			var derived_fin := ComboFinisherRegistry.get_finisher_for_element(card.infusion_element)
			if not derived_fin.is_empty():
				unlocked_finishers[derived_fin] = int(unlocked_finishers.get(derived_fin, 0)) + 1
		if not card.finisher_grant_id.is_empty():
			unlocked_finishers[card.finisher_grant_id] = int(unlocked_finishers.get(card.finisher_grant_id, 0)) + 1
			combo_finisher_id = card.finisher_grant_id
	recalculate_stats(false)


func _capture_base_stats() -> void:
	if _base_captured:
		return
	if health:
		_base_max_health = health.max_health
		_base_armor = health.armor
		_base_hp_regen_percent = health.hp_regen_percent
	if mana:
		_base_max_mana = mana.max_mana
		_base_mana_regen = mana.regen_per_second
	if owner is Player3D:
		_base_move_speed = (owner as Player3D).move_speed
	_base_captured = true


func _push_to_components(heal_hp_gain: bool) -> void:
	if health:
		var target_max_hp := (_base_max_health + bonus_max_health) * max_health_multiplier
		health.set_max_health(target_max_hp, heal_hp_gain)
		health.armor = 0.0 if force_zero_armor else (_base_armor + bonus_armor)
		health.damage_reduction_multiplier = damage_reduction_multiplier
		health.hp_regen_percent = maxf(_base_hp_regen_percent + hp_regen_percent, 0.0)

	if mana:
		var old_max := mana.max_mana
		mana.max_mana = maxf(_base_max_mana + bonus_max_mana, 1.0)
		mana.regen_per_second = maxf((_base_mana_regen + bonus_mana_regen) * mana_regen_multiplier, 0.0)
		if mana.max_mana > old_max:
			mana.restore(mana.max_mana - old_max)
		else:
			mana.current_mana = minf(mana.current_mana, mana.max_mana)

	if experience:
		experience.xp_gain_multiplier = xp_gain_multiplier

	var parent_player := get_parent() as Player3D
	if parent_player and parent_player.passives:
		parent_player.passives.sync_from_levels(passive_levels)


static func _card_key(card: CardData) -> StringName:
	return card.id if not card.id.is_empty() else StringName(card.title.to_snake_case())
