class_name StatusEffectComponent
extends Node

## Per-target deterministic elemental status tracker (Chill -> Freeze, Burn, Shock).
## Status application and thresholds are 100% deterministic ("The Unspoken Contract")
## so players can reliably plan Primer -> Detonator combos like Shatter and Plasma.

signal status_applied(element: StringName, stacks: float)
signal frozen_started(duration: float)
signal frozen_ended
signal reaction_consumed(status_name: StringName)

const FREEZE_THRESHOLD := 100.0
const DEFAULT_FREEZE_DURATION := 3.0
const CHILL_DECAY_PER_SEC := 12.0
const BURN_TICK_INTERVAL := 0.5
const BURN_BASE_DURATION := 4.0
const BURN_SPREAD_INTERVAL := 1.25
const POISON_TICK_INTERVAL := 0.5
const POISON_BASE_DURATION := 5.0
const POISON_SPREAD_INTERVAL := 1.35
const SHOCK_BASE_DURATION := 4.5
const SHOCK_DAMAGE_AMP := 0.15

var chill: float = 0.0
var freeze_timer: float = 0.0

var burn_stacks: int = 0
var burn_dps_per_stack: float = 6.0
var burn_timer: float = 0.0
var burn_source: Node = null
var _burn_tick_accum: float = 0.0
var _burn_spread_accum: float = 0.0

var poison_stacks: int = 0
var poison_dps_per_stack: float = 7.0
var poison_timer: float = 0.0
var poison_source: Node = null
var _poison_tick_accum: float = 0.0
var _poison_spread_accum: float = 0.0

var shock_stacks: int = 0
var shock_timer: float = 0.0

var _owner_actor: Node3D
var _health: HealthComponent
var _time: TimeScaleComponent
var _status_vfx: StatusVfx3D


static func find(actor: Node) -> StatusEffectComponent:
	if actor == null:
		return null
	for child in actor.get_children():
		if child is StatusEffectComponent:
			return child as StatusEffectComponent
	return null


static func ensure(actor: Node) -> StatusEffectComponent:
	var existing := find(actor)
	if existing != null:
		return existing
	var comp := StatusEffectComponent.new()
	comp.name = &"StatusEffects"
	actor.add_child(comp)
	return comp


func _ready() -> void:
	_owner_actor = get_parent() as Node3D
	if _owner_actor:
		_health = _owner_actor.get_node_or_null(^"HealthComponent") as HealthComponent
		_time = TimeScaleComponent.find(_owner_actor)
		if _health and not _health.died.is_connected(_on_owner_died):
			_health.died.connect(_on_owner_died)


func _physics_process(delta: float) -> void:
	if _health and _health.is_dead():
		_set_indicator_visible(false)
		return
	var ts := _time.scale if is_instance_valid(_time) else 1.0
	var dt := delta * ts
	if dt <= 0.0:
		return

	if freeze_timer > 0.0:
		freeze_timer = maxf(freeze_timer - dt, 0.0)
		if freeze_timer <= 0.0:
			chill = 0.0
			frozen_ended.emit()
	elif chill > 0.0:
		chill = maxf(chill - CHILL_DECAY_PER_SEC * dt, 0.0)

	if burn_stacks > 0 and burn_timer > 0.0:
		burn_timer = maxf(burn_timer - dt, 0.0)
		_burn_tick_accum += dt
		while _burn_tick_accum >= BURN_TICK_INTERVAL and burn_stacks > 0:
			_burn_tick_accum -= BURN_TICK_INTERVAL
			_tick_burn()
		_burn_spread_accum += dt
		if _burn_spread_accum >= BURN_SPREAD_INTERVAL and burn_stacks > 0:
			_burn_spread_accum = 0.0
			_try_spread_burn(false)
		if burn_timer <= 0.0:
			burn_stacks = 0
			_burn_tick_accum = 0.0
			_burn_spread_accum = 0.0

	if poison_stacks > 0 and poison_timer > 0.0:
		poison_timer = maxf(poison_timer - dt, 0.0)
		_poison_tick_accum += dt
		while _poison_tick_accum >= POISON_TICK_INTERVAL and poison_stacks > 0:
			_poison_tick_accum -= POISON_TICK_INTERVAL
			_tick_poison()
		_poison_spread_accum += dt
		if _poison_spread_accum >= POISON_SPREAD_INTERVAL and poison_stacks > 0:
			_poison_spread_accum = 0.0
			_try_spread_poison(false)
		if poison_timer <= 0.0:
			poison_stacks = 0
			_poison_tick_accum = 0.0
			_poison_spread_accum = 0.0

	if shock_stacks > 0 and shock_timer > 0.0:
		shock_timer = maxf(shock_timer - dt, 0.0)
		if shock_timer <= 0.0:
			shock_stacks = 0

	_update_visual_indicator()


func is_frozen() -> bool:
	return freeze_timer > 0.0


func is_burning() -> bool:
	return burn_stacks > 0 and burn_timer > 0.0


func is_poisoned() -> bool:
	return poison_stacks > 0 and poison_timer > 0.0


func is_shocked() -> bool:
	return shock_stacks > 0 and shock_timer > 0.0


## Movement speed multiplier applied by Chill / Freeze.
func get_move_speed_multiplier() -> float:
	if is_frozen():
		return 0.05
	if chill > 0.0:
		var chill_ratio := clampf(chill / FREEZE_THRESHOLD, 0.0, 1.0)
		return lerpf(1.0, 0.55, chill_ratio)
	return 1.0


## Damage amplification from Shock status.
func get_incoming_damage_multiplier() -> float:
	return 1.0 + SHOCK_DAMAGE_AMP if is_shocked() else 1.0


func apply_chill(amount: float, freeze_duration: float = DEFAULT_FREEZE_DURATION) -> bool:
	if amount <= 0.0 or (_health and _health.is_dead()):
		return false
	if is_frozen():
		freeze_timer = maxf(freeze_timer, freeze_duration * 0.5)
		return false
	chill = minf(chill + amount, FREEZE_THRESHOLD)
	status_applied.emit(&"frost", chill)
	if chill >= FREEZE_THRESHOLD:
		freeze_timer = freeze_duration
		chill = FREEZE_THRESHOLD
		frozen_started.emit(freeze_timer)
		if _owner_actor != null:
			AudioManager.play_sfx_at(_owner_actor, &"status_freeze", _owner_actor.global_position)
		_update_visual_indicator()
		return true
	_update_visual_indicator()
	return false


func consume_freeze() -> bool:
	if not is_frozen():
		return false
	freeze_timer = 0.0
	chill = 0.0
	reaction_consumed.emit(&"freeze")
	frozen_ended.emit()
	_update_visual_indicator()
	return true


func apply_burn(
		stacks: int = 1,
		dps_per_stack: float = 6.0,
		duration: float = BURN_BASE_DURATION,
		source: Node = null
) -> void:
	if stacks <= 0 or (_health and _health.is_dead()):
		return
	burn_stacks += stacks
	burn_dps_per_stack = maxf(burn_dps_per_stack, dps_per_stack)
	burn_timer = maxf(burn_timer, duration)
	if source != null:
		burn_source = source
	status_applied.emit(&"fire", float(burn_stacks))
	_update_visual_indicator()


func consume_burn(stacks_to_consume: int = 1) -> int:
	if not is_burning():
		return 0
	var consumed := mini(burn_stacks, maxi(stacks_to_consume, 1))
	burn_stacks = maxi(burn_stacks - consumed, 0)
	if burn_stacks == 0:
		burn_timer = 0.0
		_burn_tick_accum = 0.0
		_burn_spread_accum = 0.0
	reaction_consumed.emit(&"burn")
	_update_visual_indicator()
	return consumed


func apply_poison(
		stacks: int = 1,
		dps_per_stack: float = 7.0,
		duration: float = POISON_BASE_DURATION,
		source: Node = null
) -> void:
	if stacks <= 0 or (_health and _health.is_dead()):
		return
	poison_stacks += stacks
	poison_dps_per_stack = maxf(poison_dps_per_stack, dps_per_stack)
	poison_timer = maxf(poison_timer, duration)
	if source != null:
		poison_source = source
	status_applied.emit(&"poison", float(poison_stacks))
	_update_visual_indicator()


func apply_shock(stacks: int = 1, duration: float = SHOCK_BASE_DURATION) -> void:
	if stacks <= 0 or (_health and _health.is_dead()):
		return
	shock_stacks += stacks
	shock_timer = maxf(shock_timer, duration)
	status_applied.emit(&"lightning", float(shock_stacks))
	_update_visual_indicator()


func get_snapshot() -> Dictionary:
	return {
		"frozen": is_frozen(),
		"chill": chill,
		"burning": is_burning(),
		"burn_stacks": burn_stacks,
		"poisoned": is_poisoned(),
		"poison_stacks": poison_stacks,
		"shocked": is_shocked(),
		"shock_stacks": shock_stacks,
	}


func _tick_burn() -> void:
	if _health == null or _health.is_dead() or burn_stacks <= 0:
		return
	var dmg := burn_dps_per_stack * float(burn_stacks) * BURN_TICK_INTERVAL
	_health.take_damage(dmg, null)
	if is_inside_tree() and _owner_actor != null:
		var parent := get_tree().current_scene if get_tree().current_scene else get_tree().root
		DamageNumber3D.spawn(parent, _owner_actor.global_position + Vector3(0.0, 1.35, 0.0), _health.last_damage_taken, 0.85)


func _tick_poison() -> void:
	if _health == null or _health.is_dead() or poison_stacks <= 0:
		return
	var dmg := poison_dps_per_stack * float(poison_stacks) * POISON_TICK_INTERVAL
	_health.take_damage(dmg, null)
	if is_inside_tree() and _owner_actor != null:
		var parent := get_tree().current_scene if get_tree().current_scene else get_tree().root
		DamageNumber3D.spawn(parent, _owner_actor.global_position + Vector3(0.0, 1.35, 0.0), _health.last_damage_taken, 0.85)


func _on_owner_died() -> void:
	if burn_stacks > 0:
		_try_spread_burn(true)
	if poison_stacks > 0:
		_try_spread_poison(true)
	freeze_timer = 0.0
	chill = 0.0
	burn_stacks = 0
	burn_timer = 0.0
	poison_stacks = 0
	poison_timer = 0.0
	shock_stacks = 0
	shock_timer = 0.0
	_set_indicator_visible(false)


## Immediately spreads active Burn stacks to nearby enemies (used by Flame Slam finisher
## and death-spread). Returns the number of targets hit by spread tendrils.
func trigger_burn_spread(min_targets: int = 1, extra_radius: float = 0.0) -> int:
	if burn_stacks <= 0:
		return 0
	return _try_spread_burn(false, min_targets, extra_radius)


func _try_spread_burn(on_death: bool, min_targets: int = 0, extra_radius: float = 0.0) -> int:
	if _owner_actor == null or not is_inside_tree():
		return 0
	var spread_radius := 2.4 + maxf(extra_radius, 0.0)
	var spread_targets := maxi(1 if on_death else 0, min_targets)
	if burn_source is Player3D:
		var p := burn_source as Player3D
		if p.cards:
			spread_radius += p.cards.dot_spread_radius
			spread_targets += p.cards.dot_spread_targets
	if spread_targets <= 0 or spread_radius <= 0.0:
		return 0

	var origin := _owner_actor.global_position
	var max_sq := spread_radius * spread_radius
	var candidates: Array[Dictionary] = []
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if node == _owner_actor or not (node is Node3D):
			continue
		var enemy := node as Node3D
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc and hc.is_dead():
			continue
		var d_sq := origin.distance_squared_to(enemy.global_position)
		if d_sq <= max_sq:
			candidates.append({"node": enemy, "dist_sq": d_sq})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist_sq"]) < float(b["dist_sq"])
	)

	var share_stacks := maxi(1, int(ceil(float(burn_stacks) * 0.5))) if on_death else 1
	var fx_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root
	var spread_count := mini(spread_targets, candidates.size())
	for i in spread_count:
		var target := candidates[i]["node"] as Node3D
		var target_status := StatusEffectComponent.ensure(target)
		target_status.apply_burn(share_stacks, burn_dps_per_stack, BURN_BASE_DURATION * 0.75, burn_source)
		if fx_parent:
			DotSpreadTendril3D.spawn(fx_parent, origin + Vector3(0.0, 0.95, 0.0), target, DotSpreadTendril3D.Style.BURN, 0.34)
	return spread_count


func trigger_poison_spread(min_targets: int = 1, extra_radius: float = 0.0) -> int:
	if poison_stacks <= 0:
		return 0
	return _try_spread_poison(false, min_targets, extra_radius)


func _try_spread_poison(on_death: bool, min_targets: int = 0, extra_radius: float = 0.0) -> int:
	if _owner_actor == null or not is_inside_tree():
		return 0
	var spread_radius := 2.8 + maxf(extra_radius, 0.0)
	var spread_targets := maxi(1 if on_death else 0, min_targets)
	if poison_source is Player3D:
		var p := poison_source as Player3D
		if p.cards:
			spread_radius += p.cards.dot_spread_radius
			spread_targets += p.cards.dot_spread_targets
	if spread_targets <= 0 or spread_radius <= 0.0:
		return 0

	var origin := _owner_actor.global_position
	var max_sq := spread_radius * spread_radius
	var candidates: Array[Dictionary] = []
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if node == _owner_actor or not (node is Node3D):
			continue
		var enemy := node as Node3D
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc and hc.is_dead():
			continue
		var d_sq := origin.distance_squared_to(enemy.global_position)
		if d_sq <= max_sq:
			candidates.append({"node": enemy, "dist_sq": d_sq})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist_sq"]) < float(b["dist_sq"])
	)

	var share_stacks := maxi(1, int(ceil(float(poison_stacks) * 0.5))) if on_death else 1
	var fx_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root
	var spread_count := mini(spread_targets, candidates.size())
	for i in spread_count:
		var target := candidates[i]["node"] as Node3D
		var target_status := StatusEffectComponent.ensure(target)
		target_status.apply_poison(share_stacks, poison_dps_per_stack, POISON_BASE_DURATION * 0.8, poison_source)
		if fx_parent:
			DotSpreadTendril3D.spawn(fx_parent, origin + Vector3(0.0, 0.95, 0.0), target, DotSpreadTendril3D.Style.POISON, 0.34)
	return spread_count


func _update_visual_indicator() -> void:
	if _owner_actor == null or not is_inside_tree():
		return
	var any_active := is_frozen() or is_burning() or is_shocked() or chill > 10.0
	if not any_active:
		_set_indicator_visible(false)
		return
	_ensure_status_vfx()
	_status_vfx.visible = true
	_status_vfx.sync_state(chill / FREEZE_THRESHOLD, is_frozen(), burn_stacks if is_burning() else 0, shock_stacks if is_shocked() else 0)


func _set_indicator_visible(vis: bool) -> void:
	if is_instance_valid(_status_vfx):
		if not vis:
			_status_vfx.clear_all()
		_status_vfx.visible = vis


func _ensure_status_vfx() -> void:
	if is_instance_valid(_status_vfx):
		return
	_status_vfx = StatusVfx3D.new()
	_status_vfx.name = &"StatusVfx"
	_owner_actor.add_child(_status_vfx)
