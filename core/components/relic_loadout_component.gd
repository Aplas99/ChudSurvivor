class_name RelicLoadoutComponent
extends Node

## Manages persistent Dungeon Relics collected from 3D Relic Shrines/Chests.
## Separate from level-up cards—provides Megabonk/RoR2-style stat conversions
## and combat procs (e.g. Offensive Defense, Parry Capacitor, Momentum Boots).

signal relic_added(relic: RelicData, total_stacks: int)
signal relics_changed

const DEFAULT_RELIC_PATHS: PackedStringArray = [
	"res://data/relics/offensive_defense.tres",
	"res://data/relics/parry_capacitor.tres",
	"res://data/relics/momentum_boots.tres",
	"res://data/relics/boss_slayer_knuckles.tres",
	"res://data/relics/magnet_charm.tres",
	"res://data/relics/glass_prism.tres",
]

var collected_relics: Array[RelicData] = []
var relic_stacks: Dictionary[StringName, int] = {}
var effect_stacks: Dictionary[StringName, int] = {}

## Live combat charges granted by Relics:
var parry_capacitor_charged: bool = false
var momentum_charge: float = 0.0 # 0.0 .. 1.0

var bonus_projectiles: int = 0
var bonus_lightning_bounces: int = 0
var max_health_multiplier: float = 1.0
var xp_magnet_radius_bonus: float = 0.0
var powerup_duration_multiplier: float = 1.0


static func load_all_default_relics() -> Array[RelicData]:
	var result: Array[RelicData] = []
	for path in DEFAULT_RELIC_PATHS:
		if ResourceLoader.exists(path):
			var res := ResourceLoader.load(path)
			if res is RelicData:
				result.append(res as RelicData)
	return result


static func roll_relic_offer(count: int = 3, rng: RandomNumberGenerator = null) -> Array[RelicData]:
	var pool := load_all_default_relics()
	if pool.is_empty():
		return []
	if rng != null:
		for i in range(pool.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp := pool[i]
			pool[i] = pool[j]
			pool[j] = tmp
	else:
		pool.shuffle()
	var out: Array[RelicData] = []
	for i in mini(count, pool.size()):
		out.append(pool[i])
	return out


func add_relic(relic: RelicData) -> void:
	if relic == null:
		return
	collected_relics.append(relic)
	var key := relic.id if not relic.id.is_empty() else StringName(relic.title.to_snake_case())
	var next := int(relic_stacks.get(key, 0)) + 1
	relic_stacks[key] = next
	if not relic.effect_id.is_empty():
		effect_stacks[relic.effect_id] = int(effect_stacks.get(relic.effect_id, 0)) + 1
	_recalculate()
	relic_added.emit(relic, next)
	relics_changed.emit()


func get_effect_stacks(effect_id: StringName) -> int:
	return int(effect_stacks.get(effect_id, 0))


func has_effect(effect_id: StringName) -> bool:
	return get_effect_stacks(effect_id) > 0


## Offensive Defense: +1% Melee Damage per point of Armor per stack.
func get_armor_damage_bonus(armor_value: float) -> float:
	var stacks := get_effect_stacks(&"offensive_defense")
	if stacks <= 0 or armor_value <= 0.0:
		return 0.0
	return armor_value * 0.01 * float(stacks)


## Called when the player lands a Perfect Parry.
func notify_parry() -> void:
	if has_effect(&"parry_capacitor"):
		parry_capacitor_charged = true


## Called each physics tick with horizontal travel distance to build Momentum Boots charge.
func tick_movement(distance_moved: float, delta: float) -> void:
	if not has_effect(&"momentum_boots"):
		momentum_charge = 0.0
		return
	if distance_moved > 0.01:
		momentum_charge = minf(momentum_charge + distance_moved * 0.12, 1.0)
	else:
		momentum_charge = maxf(momentum_charge - delta * 0.35, 0.0)


## Consumes charged Relic hit multipliers (Parry Capacitor, Momentum Boots) and
## applies conditional target multipliers (Boss Slayer Knuckles).
func consume_hit_damage_multiplier(target: Node = null) -> float:
	var mult := 1.0
	if parry_capacitor_charged:
		var p_stacks := get_effect_stacks(&"parry_capacitor")
		mult *= 1.0 + 0.75 * float(maxi(p_stacks, 1))
		parry_capacitor_charged = false
	if momentum_charge > 0.05 and has_effect(&"momentum_boots"):
		var m_stacks := get_effect_stacks(&"momentum_boots")
		mult *= 1.0 + 0.40 * momentum_charge * float(m_stacks)
		momentum_charge = 0.0
	if target != null and has_effect(&"boss_slayer"):
		var is_heavy_enemy := target.is_in_group(&"boss") or target.name.contains("Boss") or (target.get(&"scale") is Vector3 and (target.get(&"scale") as Vector3).x > 1.15)
		if not is_heavy_enemy and target.has_node(^"ModelPivot"):
			var pivot := target.get_node(^"ModelPivot") as Node3D
			if pivot and pivot.scale.x > 1.15:
				is_heavy_enemy = true
		if is_heavy_enemy:
			mult *= pow(1.35, float(get_effect_stacks(&"boss_slayer")))
	return mult


func export_relics() -> Array[RelicData]:
	return collected_relics.duplicate()


func import_relics(relics: Array[RelicData]) -> void:
	collected_relics.clear()
	relic_stacks.clear()
	effect_stacks.clear()
	for r in relics:
		if r == null:
			continue
		collected_relics.append(r)
		var key := r.id if not r.id.is_empty() else StringName(r.title.to_snake_case())
		relic_stacks[key] = int(relic_stacks.get(key, 0)) + 1
		if not r.effect_id.is_empty():
			effect_stacks[r.effect_id] = int(effect_stacks.get(r.effect_id, 0)) + 1
	_recalculate()
	relics_changed.emit()


func _recalculate() -> void:
	bonus_projectiles = 0
	bonus_lightning_bounces = 0
	max_health_multiplier = 1.0
	xp_magnet_radius_bonus = 0.0
	powerup_duration_multiplier = 1.0

	for r in collected_relics:
		if r == null:
			continue
		bonus_projectiles += r.bonus_projectiles
		bonus_lightning_bounces += r.bonus_lightning_bounces
		if not is_zero_approx(r.max_health_percent_delta):
			max_health_multiplier *= maxf(1.0 + r.max_health_percent_delta, 0.25)
		xp_magnet_radius_bonus += r.xp_magnet_radius_bonus
		powerup_duration_multiplier += r.powerup_duration_percent

	var p := get_parent()
	if p != null:
		var cards := p.get_node_or_null(^"CardLoadout") as CardLoadoutComponent
		if cards:
			cards.recalculate_stats(false)
