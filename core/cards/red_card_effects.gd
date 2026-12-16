class_name RedCardEffects
extends RefCounted

## ============================================================================
## RED CARDS — GAME-BREAKING INTERACTIONS REGISTRY
## ============================================================================
## Dedicated extension point for Red-tier cards that bend or break core combat
## rules (cooldowns, health/armor math, parry explosions, lifesteal inversions,
## movement overrides, etc.).
##
## To add a new Red card:
##   1. Author a CardData .tres in res://data/cards/red/ with:
##        rarity = 3 (CardData.Rarity.RED)
##        special_effect_id = &"your_effect_id"
##   2. Handle &"your_effect_id" in any of the lifecycle hooks below.
## ============================================================================


## Runs at the end of CardLoadoutComponent.recalculate_stats().
## Use this to rewrite derived stats, clamp HP, zero cooldowns, invert armor, etc.
static func modify_final_stats(loadout: CardLoadoutComponent) -> void:
	# Example 1: BRAINROT OVERCLOCK
	# Halves Max HP and strips Armor to 0, but massively overclocks Melee Damage & Attack Speed.
	if loadout.has_red_effect(&"brainrot_overclock"):
		var stacks := loadout.get_red_effect_stacks(&"brainrot_overclock")
		loadout.max_health_multiplier *= pow(0.5, stacks)
		loadout.force_zero_armor = true
		loadout.melee_damage_multiplier += 2.0 * stacks
		loadout.attack_speed_multiplier += 1.0 * stacks

	# Example 2: INFINITE COPIUM
	# Dodge cancels any attack frame with full-duration i-frames, and removes
	# Sword Dash cooldown & MP cost.
	if loadout.has_red_effect(&"infinite_copium"):
		loadout.zero_dodge_cooldown = true
		loadout.dodge_cancels_any_frame = true
		loadout.full_dodge_iframes = true
		loadout.zero_sword_dash_cooldown = true
		loadout.free_sword_dash = true

	# --- ADD NEW STAT-BREAKING RED CARD RULES BELOW ---


## Runs whenever the player lands a melee hit on an enemy.
static func on_attack_hit(
		_player: Player3D,
		_loadout: CardLoadoutComponent,
		_target: Node,
		_damage_dealt: float
) -> void:
	# Hook for on-hit Red cards (chain lightning, execute thresholds, self-damage procs, etc.).
	pass


## Runs whenever the player takes unblocked damage.
static func on_player_hurt(
		_player: Player3D,
		_loadout: CardLoadoutComponent,
		_damage_taken: float,
		_from_hitbox: HitboxComponent
) -> void:
	# Hook for thorns, rage stacks, damage-to-mana conversion, time-stop counterattacks, etc.
	pass


## Runs when the player lands a Perfect Parry.
static func on_parry(
		_player: Player3D,
		_loadout: CardLoadoutComponent,
		_from_hitbox: HitboxComponent
) -> void:
	# Hook for parry shockwaves, instant kills on parried enemies, full heals, etc.
	pass


## Runs when the player triggers a Perfect Dodge.
static func on_perfect_dodge(
		_player: Player3D,
		_loadout: CardLoadoutComponent,
		_from_hitbox: HitboxComponent
) -> void:
	# Hook for dodge clones, extended global slow-mo, guaranteed next-hit mega-crits, etc.
	pass


## Runs whenever an enemy dies while the player is alive.
static func on_enemy_killed(
		_player: Player3D,
		_loadout: CardLoadoutComponent,
		_enemy: Node
) -> void:
	# Hook for corpse explosions, permanent scaling per kill, instant cooldown resets, etc.
	pass
