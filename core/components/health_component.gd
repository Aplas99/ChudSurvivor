class_name HealthComponent
extends Node

## Current/max health for any damageable actor. Listens to a hurtbox and
## applies each landed hit's damage after Armor (LoL hyperbolic curve) and
## multiplicative % damage reduction; owners react through the signals.

signal damaged(amount: float, hitbox: HitboxComponent)
signal healed(amount: float)
signal died

@export var max_health: float = 100.0
@export var hurtbox: HurtboxComponent
## Additive armor rating converted via K / (K + Armor). Every +1 Armor = +1% EHP when K = 100.
@export var armor: float = 0.0
@export var armor_constant: float = 100.0
## Passive percentage HP regeneration per second (e.g. 0.015 = 1.5% Max HP/s).
@export var hp_regen_percent: float = 0.0

## Product of all multiplicative % damage reduction sources: prod(1.0 - dr_i).
var damage_reduction_multiplier: float = 1.0
var current_health: float = 0.0
var last_damage_taken: float = 0.0


func _ready() -> void:
	current_health = max_health
	if hurtbox:
		hurtbox.hurt.connect(_on_hurt)


func _physics_process(delta: float) -> void:
	if is_dead() or hp_regen_percent <= 0.0 or current_health >= max_health:
		return
	var regen_amount := get_hp_regen_per_second() * delta
	if regen_amount > 0.0:
		heal(regen_amount)


func get_hp_regen_per_second() -> float:
	return max_health * maxf(hp_regen_percent, 0.0)


func is_dead() -> bool:
	return current_health <= 0.0


func get_armor_damage_multiplier() -> float:
	var k := maxf(armor_constant, 1.0)
	if armor >= 0.0:
		return k / (k + armor)
	return 2.0 - (k / (k - armor))


func get_total_damage_multiplier() -> float:
	return get_armor_damage_multiplier() * maxf(damage_reduction_multiplier, 0.0)


func get_effective_health() -> float:
	var mult := get_total_damage_multiplier()
	if mult <= 0.0001:
		return max_health * 10000.0
	return max_health / mult


func get_damage_reduction_percent() -> float:
	return (1.0 - get_total_damage_multiplier()) * 100.0


func compute_mitigated_damage(raw_amount: float) -> float:
	if raw_amount <= 0.0:
		return 0.0
	var amp := 1.0
	var parent_node := get_parent()
	if parent_node != null:
		var st := StatusEffectComponent.find(parent_node)
		if st != null:
			amp = st.get_incoming_damage_multiplier()
	return maxf(raw_amount * amp * get_total_damage_multiplier(), 0.0)


func set_max_health(new_max: float, heal_delta: bool = true) -> void:
	var clamped_max := maxf(new_max, 1.0)
	var delta := clamped_max - max_health
	max_health = clamped_max
	if heal_delta and delta > 0.0 and not is_dead():
		current_health = minf(current_health + delta, max_health)
	else:
		current_health = minf(current_health, max_health)


func take_damage(amount: float, hitbox: HitboxComponent = null) -> void:
	if is_dead() or amount <= 0.0:
		return
	var final_damage := compute_mitigated_damage(amount)
	if final_damage <= 0.0:
		return
	var p := get_parent()
	if p != null:
		var buffs := p.get_node_or_null(^"PowerupBuffs") as PowerupBuffComponent
		if buffs != null:
			final_damage = buffs.absorb_damage(final_damage)
	if final_damage <= 0.0:
		last_damage_taken = 0.0
		return
	last_damage_taken = final_damage
	current_health = maxf(current_health - final_damage, 0.0)
	damaged.emit(final_damage, hitbox)
	if is_dead():
		died.emit()


func heal(amount: float) -> void:
	if is_dead() or amount <= 0.0:
		return
	var before := current_health
	current_health = minf(current_health + amount, max_health)
	healed.emit(current_health - before)


func reset() -> void:
	current_health = max_health
	last_damage_taken = 0.0


func _on_hurt(hitbox: HitboxComponent) -> void:
	take_damage(hitbox.damage, hitbox)
