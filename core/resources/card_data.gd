class_name CardData
extends Resource

## Data schema for a level-up buff card.
## Authored .tres cards live in res://data/cards/{normal,advanced,legendary,red}/.

enum Rarity {
	NORMAL,
	ADVANCED,
	LEGENDARY,
	RED,
}

@export_group("Identity")
@export var id: StringName = &""
@export var title: String = "Untitled Card"
@export var rarity: Rarity = Rarity.NORMAL
@export_multiline var flavor_text: String = ""
## Optional custom stat summary. Leave empty to auto-generate lines from modifiers.
@export_multiline var description_override: String = ""
## Maximum times this card can be stacked (0 = unlimited).
@export var max_stacks: int = 0

@export_group("Offense")
@export var melee_damage_flat: float = 0.0
@export var melee_damage_percent: float = 0.0
@export var attack_speed_percent: float = 0.0
@export var crit_chance: float = 0.0
@export var crit_damage_percent: float = 0.0
@export var knockback_percent: float = 0.0
@export var lifesteal_percent: float = 0.0

@export_group("Defense")
## Additive armor rating converted via hyperbolic formula: K / (K + Armor).
@export var armor: float = 0.0
## Multiplicative % damage reduction source (e.g. 0.15 = 15% less damage taken).
@export var damage_reduction_percent: float = 0.0
@export var max_health_flat: float = 0.0

@export_group("Utility")
@export var max_mana_flat: float = 0.0
@export var mana_regen_flat: float = 0.0
@export var move_speed_percent: float = 0.0
@export var xp_gain_percent: float = 0.0

@export_group("Red / Game-Breaking")
## Identifier dispatched to RedCardEffects for rule-breaking interactions.
@export var special_effect_id: StringName = &""
## Human-readable description of the game-breaking rule change shown on the card.
@export_multiline var special_effect_summary: String = ""


func get_rarity_name() -> String:
	match rarity:
		Rarity.NORMAL:
			return "NORMAL"
		Rarity.ADVANCED:
			return "ADVANCED"
		Rarity.LEGENDARY:
			return "LEGENDARY"
		Rarity.RED:
			return "RED // GAME-BREAKING"
	return "NORMAL"


## Returns [gradient_start, gradient_end] for each rarity's visual accent.
func get_gradient_colors() -> PackedColorArray:
	match rarity:
		Rarity.NORMAL:
			# Grey -> Blue gradient accent
			return PackedColorArray([Color(0.56, 0.60, 0.67, 1.0), Color(0.20, 0.52, 0.96, 1.0)])
		Rarity.ADVANCED:
			# Purple -> Black gradient accent
			return PackedColorArray([Color(0.62, 0.24, 0.94, 1.0), Color(0.07, 0.05, 0.10, 1.0)])
		Rarity.LEGENDARY:
			# Purple -> Gold gradient accent
			return PackedColorArray([Color(0.55, 0.18, 0.92, 1.0), Color(0.98, 0.78, 0.22, 1.0)])
		Rarity.RED:
			# Crimson Red -> Dark Blood gradient accent
			return PackedColorArray([Color(0.96, 0.12, 0.20, 1.0), Color(0.16, 0.02, 0.04, 1.0)])
	return PackedColorArray([Color(0.56, 0.60, 0.67, 1.0), Color(0.20, 0.52, 0.96, 1.0)])


func get_border_color() -> Color:
	match rarity:
		Rarity.NORMAL:
			return Color(0.38, 0.64, 0.96, 0.95)
		Rarity.ADVANCED:
			return Color(0.68, 0.34, 0.98, 0.95)
		Rarity.LEGENDARY:
			return Color(0.98, 0.80, 0.28, 1.0)
		Rarity.RED:
			return Color(1.0, 0.18, 0.26, 1.0)
	return Color(0.5, 0.6, 0.8, 0.9)


func get_stat_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	if not description_override.is_empty():
		for raw_line in description_override.split("\n", false):
			lines.append(raw_line.strip_edges())
		return lines

	if not is_zero_approx(melee_damage_flat):
		lines.append("%s%d Melee Damage" % [_sign_str(melee_damage_flat), roundi(melee_damage_flat)])
	if not is_zero_approx(melee_damage_percent):
		lines.append("%s%d%% Melee Damage" % [_sign_str(melee_damage_percent), roundi(melee_damage_percent * 100.0)])
	if not is_zero_approx(attack_speed_percent):
		lines.append("%s%d%% Attack Speed" % [_sign_str(attack_speed_percent), roundi(attack_speed_percent * 100.0)])
	if not is_zero_approx(crit_chance):
		lines.append("%s%d%% Crit Chance" % [_sign_str(crit_chance), roundi(crit_chance * 100.0)])
	if not is_zero_approx(crit_damage_percent):
		lines.append("%s%d%% Crit Damage" % [_sign_str(crit_damage_percent), roundi(crit_damage_percent * 100.0)])
	if not is_zero_approx(knockback_percent):
		lines.append("%s%d%% Knockback" % [_sign_str(knockback_percent), roundi(knockback_percent * 100.0)])
	if not is_zero_approx(lifesteal_percent):
		lines.append("%s%d%% Lifesteal" % [_sign_str(lifesteal_percent), roundi(lifesteal_percent * 100.0)])

	if not is_zero_approx(armor):
		lines.append("%s%d Armor" % [_sign_str(armor), roundi(armor)])
	if not is_zero_approx(damage_reduction_percent):
		lines.append("%d%% Less Damage Taken" % roundi(damage_reduction_percent * 100.0))
	if not is_zero_approx(max_health_flat):
		lines.append("%s%d Max HP" % [_sign_str(max_health_flat), roundi(max_health_flat)])

	if not is_zero_approx(max_mana_flat):
		lines.append("%s%d Max MP" % [_sign_str(max_mana_flat), roundi(max_mana_flat)])
	if not is_zero_approx(mana_regen_flat):
		lines.append("%s%.1f MP/s Regen" % [_sign_str(mana_regen_flat), mana_regen_flat])
	if not is_zero_approx(move_speed_percent):
		lines.append("%s%d%% Move Speed" % [_sign_str(move_speed_percent), roundi(move_speed_percent * 100.0)])
	if not is_zero_approx(xp_gain_percent):
		lines.append("%s%d%% XP Gain" % [_sign_str(xp_gain_percent), roundi(xp_gain_percent * 100.0)])

	if not special_effect_summary.is_empty():
		for raw_line in special_effect_summary.split("\n", false):
			lines.append(raw_line.strip_edges())

	return lines


static func _sign_str(value: float) -> String:
	return "+" if value > 0.0 else ""
