class_name CombatScaling
extends RefCounted

## Exponential combat scaling & compact number formatting for Chud Survivor.
## Progression milestones:
##   - Level 1–2 / Wave 1–2 : 10s (deliberate starter melee & parries)
##   - Level 3+  / Wave 3+  : 100s (breaks past the 2–3 threshold)
##   - Mid-game  (Lv 8–11)  : 10,000s
##   - Late-game (Lv 13–17) : 100,000s -> Millions
##   - Endgame peak builds  : 1,000,000,000+ (1 Billion+ via multiplicative cards & over-crits)


## Player damage multiplier driven by Player Level.
## Starts at 1.0x at Lv 1 (10s), climbs gently at Lv 2 (2.2x), breaks into 100s
## at Lv 3 (6.0x), and compounds exponentially from Lv 3 onward.
static func get_player_power_multiplier(level: int) -> float:
	var lvl := maxi(level, 1)
	if lvl == 1:
		return 1.0
	if lvl == 2:
		return 2.2
	return 6.0 * pow(2.25, float(lvl - 3))


## Exponential enemy HP multiplier driven by Wave and Player Level.
## Stays in the 10s at Wave 1 / Lv 1 (65 HP), enters 100s at Wave 2–3,
## climbs into 10Ks -> 100Ks -> Millions in late waves.
static func get_enemy_hp_multiplier(wave: int, player_level: int) -> float:
	var tier := float(maxi(wave - 1, 0)) * 0.75 + float(maxi(player_level - 1, 0)) * 0.45
	if tier <= 1.0:
		return lerpf(1.0, 2.0, maxf(tier, 0.0))
	return 2.0 * pow(2.35, tier - 1.0)


## Boss HP multiplier: always at least 2,500 HP (thousands on first boss,
## hundreds of thousands by Wave 6, millions by Wave 9+).
static func get_boss_max_health(base_zombie_hp: float, wave: int, player_level: int) -> float:
	var scaled := base_zombie_hp * get_enemy_hp_multiplier(wave, player_level) * 18.0
	return roundf(maxf(2500.0, scaled))


## Compact, float-safe formatter supporting up to Trillions with zero 32-bit int overflow.
static func format_number(value: float) -> String:
	var sign_prefix := "-" if value < 0.0 else ""
	var v := absf(value)
	if v < 10_000.0:
		return sign_prefix + str(roundi(v))
	if v < 100_000.0:
		return sign_prefix + "%.1fK" % (v / 1_000.0)
	if v < 1_000_000.0:
		return sign_prefix + "%.0fK" % (v / 1_000.0)
	if v < 100_000_000.0:
		return sign_prefix + "%.2fM" % (v / 1_000_000.0)
	if v < 1_000_000_000.0:
		return sign_prefix + "%.1fM" % (v / 1_000_000.0)
	if v < 1_000_000_000_000.0:
		return sign_prefix + "%.2fB" % (v / 1_000_000_000.0)
	return sign_prefix + "%.2fT" % (v / 1_000_000_000_000.0)
