class_name PityRoll
extends RefCounted

## Flat-increment bad-luck protection and Pseudo-Random Distribution (PRD)
## helper (Wyatt Cheng's "Flat Increments" tool).
##
## Two modes:
##   1. Pity counter: tracks consecutive misses and adds `increment` to weight
##      or probability until a hit occurs, then resets to 0.
##   2. PRD roll (`roll_prd`): smooths fractional combat probabilities (such as
##      early crit chance) so players avoid painful dry streaks while keeping
##      accurate long-run frequency.

var misses: int = 0


func reset() -> void:
	misses = 0


func record_miss() -> void:
	misses += 1


func record_hit() -> void:
	misses = 0


func get_boosted_value(base_value: float, increment_per_miss: float) -> float:
	return base_value + float(misses) * increment_per_miss


## Rolls a flat-increment probability in [0, 1]. On miss, increments `misses`
## so subsequent rolls are progressively more likely until a hit resets it.
func roll_pity(base_chance: float, increment_per_miss: float, rng: RandomNumberGenerator = null) -> bool:
	if base_chance <= 0.0:
		return false
	if base_chance >= 1.0:
		misses = 0
		return true
	var effective := clampf(base_chance + float(misses) * increment_per_miss, 0.0, 1.0)
	var r := rng.randf() if rng != null else randf()
	if r < effective:
		misses = 0
		return true
	misses += 1
	return false


## Pseudo-Random Distribution roll for fractional combat odds (0..1).
## Uses a smooth ramp: C * (misses + 1), calibrated so low chances (e.g. 15%)
## almost never go 10+ attempts dry while matching the target probability.
func roll_prd(target_chance: float, rng: RandomNumberGenerator = null) -> bool:
	if target_chance <= 0.0:
		return false
	if target_chance >= 1.0:
		misses = 0
		return true
	# Smooth approximation of Warcraft/Dota PRD constant C(p) in [0, 1].
	var p := clampf(target_chance, 0.001, 0.999)
	var c := clampf(p * p * 0.72 + p * 0.28, 0.01, p)
	var effective := clampf(c * float(misses + 1), 0.0, 1.0)
	var r := rng.randf() if rng != null else randf()
	if r < effective:
		misses = 0
		return true
	misses += 1
	return false
