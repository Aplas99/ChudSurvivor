class_name CardLoadoutComponent
extends Node

## Manages the player's collected buff cards, aggregates all stat modifiers
## (additive Armor -> hyperbolic DR, multiplicative % DR, offense, utility),
## and dispatches Red card game-breaking hooks.

signal card_added(card: CardData, total_stacks: int)
signal stats_updated

@export var health: HealthComponent
@export var mana: ManaComponent
@export var experience: ExperienceComponent

## Ordered history of every card picked this run.
var collected_cards: Array[CardData] = []
## Stack counts keyed by card id (or snake_case title).
var card_stacks: Dictionary[StringName, int] = {}
## Stack counts of active Red special_effect_id hooks.
var red_effects: Dictionary[StringName, int] = {}

# Base values captured on _ready() before any card modifiers apply.
var _base_max_health: float = 100.0
var _base_armor: float = 0.0
var _base_max_mana: float = 50.0
var _base_mana_regen: float = 2.0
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

var bonus_max_mana: float = 0.0
var bonus_mana_regen: float = 0.0
var move_speed_multiplier: float = 1.0
var xp_gain_multiplier: float = 1.0

# Rule-breaking flags toggled by RedCardEffects.
var force_zero_armor: bool = false
var zero_dodge_cooldown: bool = false
var zero_sword_dash_cooldown: bool = false
var free_sword_dash: bool = false


func _ready() -> void:
	_capture_base_stats()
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

	recalculate_stats(true)
	card_added.emit(card, next_stacks)


func get_card_stacks(card: CardData) -> int:
	if card == null:
		return 0
	return int(card_stacks.get(_card_key(card), 0))


func has_red_effect(effect_id: StringName) -> bool:
	return int(red_effects.get(effect_id, 0)) > 0


func get_red_effect_stacks(effect_id: StringName) -> int:
	return int(red_effects.get(effect_id, 0))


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

	bonus_max_mana = 0.0
	bonus_mana_regen = 0.0
	move_speed_multiplier = 1.0
	xp_gain_multiplier = 1.0

	force_zero_armor = false
	zero_dodge_cooldown = false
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

		bonus_max_mana += card.max_mana_flat
		bonus_mana_regen += card.mana_regen_flat
		move_speed_multiplier += card.move_speed_percent
		xp_gain_multiplier += card.xp_gain_percent

	# Apply Red-card rule-breaking overrides last.
	RedCardEffects.modify_final_stats(self)

	# Keep only non-negative/lower safety floors — no upper stat caps.
	melee_damage_multiplier = maxf(melee_damage_multiplier, 0.1)
	attack_speed_multiplier = maxf(attack_speed_multiplier, 0.1)
	crit_chance = maxf(crit_chance, 0.0)
	crit_damage_multiplier = maxf(crit_damage_multiplier, 1.0)
	knockback_multiplier = maxf(knockback_multiplier, 0.1)
	lifesteal_percent = maxf(lifesteal_percent, 0.0)
	move_speed_multiplier = maxf(move_speed_multiplier, 0.1)
	xp_gain_multiplier = maxf(xp_gain_multiplier, 0.1)

	_push_to_components(heal_hp_gain)
	stats_updated.emit()


## Computes melee hit damage including flat bonus, % bonus, and uncapped crit tiers.
## Crit chance above 100% guarantees crits and rolls for multi-tier over-crits.
## Returns {"damage": float, "is_crit": bool, "crit_tiers": int}.
func roll_melee_hit(base_damage: float, attack_multiplier: float = 1.0) -> Dictionary:
	var dmg := (base_damage + melee_damage_flat) * attack_multiplier * melee_damage_multiplier
	var crit_tiers := 0
	if crit_chance > 0.0:
		crit_tiers = int(floor(crit_chance))
		var remainder := crit_chance - float(crit_tiers)
		if remainder > 0.0 and randf() < remainder:
			crit_tiers += 1
	if crit_tiers > 0:
		var bonus_per_tier := maxf(crit_damage_multiplier - 1.0, 0.0)
		dmg *= 1.0 + bonus_per_tier * float(crit_tiers)
	return {
		"damage": maxf(dmg, 1.0),
		"is_crit": crit_tiers > 0,
		"crit_tiers": crit_tiers,
	}


func get_effective_melee_damage(base_damage: float = 18.0) -> float:
	return maxf((base_damage + melee_damage_flat) * melee_damage_multiplier, 1.0)


func get_multiplicative_dr_percent() -> float:
	return (1.0 - maxf(damage_reduction_multiplier, 0.0)) * 100.0


func get_effective_move_speed() -> float:
	_capture_base_stats()
	return _base_move_speed * move_speed_multiplier


func notify_attack_hit(player: Player3D, target: Node, damage_dealt: float) -> void:
	if lifesteal_percent > 0.0 and health and damage_dealt > 0.0:
		health.heal(damage_dealt * lifesteal_percent)
	RedCardEffects.on_attack_hit(player, self, target, damage_dealt)


func notify_player_hurt(player: Player3D, damage_taken: float, from_hitbox: HitboxComponent) -> void:
	RedCardEffects.on_player_hurt(player, self, damage_taken, from_hitbox)


func notify_parry(player: Player3D, from_hitbox: HitboxComponent) -> void:
	RedCardEffects.on_parry(player, self, from_hitbox)


func notify_perfect_dodge(player: Player3D, from_hitbox: HitboxComponent) -> void:
	RedCardEffects.on_perfect_dodge(player, self, from_hitbox)


func notify_enemy_killed(player: Player3D, enemy: Node) -> void:
	RedCardEffects.on_enemy_killed(player, self, enemy)


func export_cards() -> Array[CardData]:
	return collected_cards.duplicate()


func import_cards(cards: Array[CardData]) -> void:
	collected_cards.clear()
	card_stacks.clear()
	red_effects.clear()
	for card in cards:
		if card == null:
			continue
		collected_cards.append(card)
		var key := _card_key(card)
		card_stacks[key] = int(card_stacks.get(key, 0)) + 1
		if not card.special_effect_id.is_empty():
			red_effects[card.special_effect_id] = int(red_effects.get(card.special_effect_id, 0)) + 1
	recalculate_stats(false)


func _capture_base_stats() -> void:
	if _base_captured:
		return
	if health:
		_base_max_health = health.max_health
		_base_armor = health.armor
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

	if mana:
		var old_max := mana.max_mana
		mana.max_mana = maxf(_base_max_mana + bonus_max_mana, 1.0)
		mana.regen_per_second = maxf(_base_mana_regen + bonus_mana_regen, 0.0)
		if mana.max_mana > old_max:
			mana.restore(mana.max_mana - old_max)
		else:
			mana.current_mana = minf(mana.current_mana, mana.max_mana)

	if experience:
		experience.xp_gain_multiplier = xp_gain_multiplier


static func _card_key(card: CardData) -> StringName:
	return card.id if not card.id.is_empty() else StringName(card.title.to_snake_case())
