class_name PowerupBuffComponent
extends Node

## Manages temporary Megabonk-style floor powerup buffs active on the player:
##   - &"xp_vacuum":  Instantly pulls every XP pickup on the map to the player.
##   - &"frenzy":     10s of +60% Attack Speed & +35% Move Speed.
##   - &"mana_surge": 10s of 0 MP skill costs + rapid +15 MP/s regeneration.
##   - &"shield":     12s Aegis overshield absorbing up to 60% Max HP damage.

signal buff_started(buff_id: StringName, duration: float)
signal buff_ended(buff_id: StringName)

const DEFAULT_DURATIONS: Dictionary[StringName, float] = {
	&"frenzy": 10.0,
	&"mana_surge": 10.0,
	&"shield": 12.0,
}

## Remaining seconds keyed by buff ID.
var active_timers: Dictionary[StringName, float] = {}
var max_durations: Dictionary[StringName, float] = {}
## Current temporary Aegis Shield HP pool.
var shield_hp: float = 0.0
var shield_max_hp: float = 0.0


func _physics_process(delta: float) -> void:
	if active_timers.is_empty():
		return
	var expired: Array[StringName] = []
	for buff_id: StringName in active_timers:
		var next_t := float(active_timers[buff_id]) - delta
		if next_t <= 0.0:
			expired.append(buff_id)
		else:
			active_timers[buff_id] = next_t
	for bid in expired:
		active_timers.erase(bid)
		max_durations.erase(bid)
		if bid == &"shield":
			shield_hp = 0.0
			shield_max_hp = 0.0
		buff_ended.emit(bid)

	# Mana Surge continuously tops off MP
	if has_buff(&"mana_surge"):
		var mana := get_parent().get_node_or_null(^"ManaComponent") as ManaComponent if get_parent() else null
		if mana:
			mana.restore(15.0 * delta)


func activate_powerup(buff_id: StringName, duration_override: float = -1.0) -> void:
	var owner_node := get_parent()
	if buff_id == &"xp_vacuum":
		_trigger_xp_vacuum()
		buff_started.emit(&"xp_vacuum", 0.0)
		return

	var dur_mult := 1.0
	if owner_node:
		var relics := owner_node.get_node_or_null(^"RelicLoadout") as RelicLoadoutComponent
		if relics:
			dur_mult = relics.powerup_duration_multiplier
	var base_dur := duration_override if duration_override > 0.0 else float(DEFAULT_DURATIONS.get(buff_id, 10.0))
	var final_dur := base_dur * dur_mult

	active_timers[buff_id] = maxf(float(active_timers.get(buff_id, 0.0)), final_dur)
	max_durations[buff_id] = maxf(float(max_durations.get(buff_id, 0.0)), final_dur)

	if buff_id == &"shield" and owner_node:
		var hc := owner_node.get_node_or_null(^"HealthComponent") as HealthComponent
		var max_hp := hc.max_health if hc else 100.0
		shield_max_hp = roundf(max_hp * 0.60)
		shield_hp = shield_max_hp
	elif buff_id == &"mana_surge" and owner_node:
		var mana := owner_node.get_node_or_null(^"ManaComponent") as ManaComponent
		if mana:
			mana.restore(mana.max_mana * 0.5)

	buff_started.emit(buff_id, final_dur)


func has_buff(buff_id: StringName) -> bool:
	return float(active_timers.get(buff_id, 0.0)) > 0.0


func get_remaining(buff_id: StringName) -> float:
	return float(active_timers.get(buff_id, 0.0))


func get_ratio(buff_id: StringName) -> float:
	var max_d := float(max_durations.get(buff_id, 1.0))
	return clampf(get_remaining(buff_id) / maxf(max_d, 0.01), 0.0, 1.0)


func get_attack_speed_multiplier() -> float:
	return 1.60 if has_buff(&"frenzy") else 1.0


func get_move_speed_multiplier() -> float:
	return 1.35 if has_buff(&"frenzy") else 1.0


func is_mana_free() -> bool:
	return has_buff(&"mana_surge")


## Absorbs incoming damage with temporary Aegis Shield before HP takes damage.
## Returns remaining unabsorbed damage.
func absorb_damage(amount: float) -> float:
	if amount <= 0.0 or shield_hp <= 0.0 or not has_buff(&"shield"):
		return amount
	var absorbed := minf(shield_hp, amount)
	shield_hp -= absorbed
	if shield_hp <= 0.0:
		shield_hp = 0.0
		active_timers.erase(&"shield")
		max_durations.erase(&"shield")
		buff_ended.emit(&"shield")
	return maxf(amount - absorbed, 0.0)


func export_state() -> Dictionary:
	return {
		"active_timers": active_timers.duplicate(),
		"max_durations": max_durations.duplicate(),
		"shield_hp": shield_hp,
		"shield_max_hp": shield_max_hp,
	}


func import_state(state: Dictionary) -> void:
	active_timers.clear()
	max_durations.clear()
	var t_dict: Dictionary = state.get("active_timers", {})
	for k in t_dict:
		active_timers[StringName(k)] = float(t_dict[k])
	var m_dict: Dictionary = state.get("max_durations", {})
	for k in m_dict:
		max_durations[StringName(k)] = float(m_dict[k])
	shield_hp = float(state.get("shield_hp", 0.0))
	shield_max_hp = float(state.get("shield_max_hp", 0.0))


func _trigger_xp_vacuum() -> void:
	if not is_inside_tree():
		return
	for node in get_tree().get_nodes_in_group(&"xp_pickups"):
		if node.has_method(&"collect"):
			node.call(&"collect")
