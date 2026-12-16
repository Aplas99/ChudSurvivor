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
## Percentage of Max HP regenerated per second (e.g. 0.015 = +1.5% Max HP/s).
@export var hp_regen_percent: float = 0.0

@export_group("Utility")
@export var max_mana_flat: float = 0.0
@export var mana_regen_flat: float = 0.0
## Percentage bonus to MP regeneration rate (e.g. 0.20 = +20% MP Regen).
@export var mana_regen_percent: float = 0.0
@export var move_speed_percent: float = 0.0
@export var xp_gain_percent: float = 0.0

@export_group("Build Scaling (Uncapped)")
## Multiplicative total-damage multiplier (e.g. 1.75 = x1.75 MORE total damage, compounds across cards).
@export var damage_more_multiplier: float = 1.0
@export var bonus_projectiles: int = 0
@export var bonus_lightning_bounces: int = 0
@export var dot_spread_radius: float = 0.0
@export var dot_spread_targets: int = 0
@export var perfect_dodge_window_bonus: float = 0.0
@export var bullet_time_duration_bonus: float = 0.0
@export var passive_power_percent: float = 0.0
@export var passive_radius_flat: float = 0.0

@export_group("Passives, Infusions & Triggers")
## Passive ability ID unlocked by this card (e.g. &"frost_orbit", &"burn_aura").
@export var passive_grant_id: StringName = &""
## Optional prerequisite passive ID required before this card can be drafted.
@export var required_passive_id: StringName = &""
## Optional weapon infusion element unlocked by this card (e.g. &"lightning", &"fire", &"frost", &"poison").
## Automatically imbues all attacks and derives the matching Combo 3 Finisher element.
@export var infusion_element: StringName = &""
## Optional prerequisite element required before this enhancement card can be drafted
## (e.g. &"lightning" requires unlocking Mr. Electric first).
@export var required_element: StringName = &""
## Optional Combo 3 Finisher override unlocked/equipped by this card
## (&"lightning_strike", &"frost_nova", &"flame_slam", &"venom_rend").
@export var finisher_grant_id: StringName = &""
## Alias for finisher_grant_id so cards authored with either property work seamlessly.
@export var combo3_finisher_id: StringName = &""
## All-rarity triggered effect ID dispatched to CardTriggerDispatcher (e.g. &"perfect_dodge_lightning").
@export var trigger_effect_id: StringName = &""
@export_multiline var trigger_effect_summary: String = ""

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
	if not is_zero_approx(hp_regen_percent):
		lines.append("%s%.1f%% Max HP/s Regen" % [_sign_str(hp_regen_percent), hp_regen_percent * 100.0])

	if not is_zero_approx(max_mana_flat):
		lines.append("%s%d Max MP" % [_sign_str(max_mana_flat), roundi(max_mana_flat)])
	if not is_zero_approx(mana_regen_percent):
		lines.append("%s%d%% MP Regen" % [_sign_str(mana_regen_percent), roundi(mana_regen_percent * 100.0)])
	if not is_zero_approx(mana_regen_flat):
		lines.append("%s%.1f MP/s Regen" % [_sign_str(mana_regen_flat), mana_regen_flat])
	if not is_zero_approx(move_speed_percent):
		lines.append("%s%d%% Move Speed" % [_sign_str(move_speed_percent), roundi(move_speed_percent * 100.0)])
	if not is_zero_approx(xp_gain_percent):
		lines.append("%s%d%% XP Gain" % [_sign_str(xp_gain_percent), roundi(xp_gain_percent * 100.0)])

	if damage_more_multiplier > 1.001:
		lines.append("x%.2f Total Damage (Multiplicative)" % damage_more_multiplier)
	if bonus_projectiles != 0:
		lines.append("%s%d Projectile%s" % [_sign_str(bonus_projectiles), bonus_projectiles, "s" if absi(bonus_projectiles) != 1 else ""])
	if bonus_lightning_bounces != 0:
		lines.append("%s%d Lightning Bounce%s" % [_sign_str(bonus_lightning_bounces), bonus_lightning_bounces, "s" if absi(bonus_lightning_bounces) != 1 else ""])
	if not is_zero_approx(dot_spread_radius):
		lines.append("%s%.1fm DoT Spread Radius" % [_sign_str(dot_spread_radius), dot_spread_radius])
	if dot_spread_targets != 0:
		lines.append("%s%d DoT Spread Target%s" % [_sign_str(dot_spread_targets), dot_spread_targets, "s" if absi(dot_spread_targets) != 1 else ""])
	if not is_zero_approx(perfect_dodge_window_bonus):
		lines.append("%s%.2fs Perfect Dodge Window" % [_sign_str(perfect_dodge_window_bonus), perfect_dodge_window_bonus])
	if not is_zero_approx(bullet_time_duration_bonus):
		lines.append("%s%.2fs Bullet Time" % [_sign_str(bullet_time_duration_bonus), bullet_time_duration_bonus])
	if not is_zero_approx(passive_power_percent):
		lines.append("%s%d%% Passive Power" % [_sign_str(passive_power_percent), roundi(passive_power_percent * 100.0)])
	if not is_zero_approx(passive_radius_flat):
		lines.append("%s%.1fm Passive Radius" % [_sign_str(passive_radius_flat), passive_radius_flat])

	if not passive_grant_id.is_empty():
		lines.append("PASSIVE: Unlocks / Upgrades %s" % String(passive_grant_id).replace("_", " ").capitalize())
	if not infusion_element.is_empty():
		var elem_name := ComboFinisherRegistry.get_element_display_name(infusion_element)
		lines.append("ELEMENT UNLOCK: Imbues attacks & Combo 3 with %s" % elem_name)
	if not required_element.is_empty():
		var req_name := ComboFinisherRegistry.get_element_display_name(required_element)
		lines.append("ENHANCES: %s" % req_name)
	if not finisher_grant_id.is_empty():
		lines.append("COMBO 3 FINISHER: %s" % ComboFinisherRegistry.get_display_name(finisher_grant_id))
	if not trigger_effect_summary.is_empty():
		for raw_line in trigger_effect_summary.split("\n", false):
			lines.append(raw_line.strip_edges())

	if not special_effect_summary.is_empty():
		for raw_line in special_effect_summary.split("\n", false):
			lines.append(raw_line.strip_edges())

	return lines


static func _sign_str(value: float) -> String:
	return "+" if value > 0.0 else ""
