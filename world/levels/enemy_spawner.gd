class_name EnemySpawner
extends Node3D

## Dynamic wave-based enemy spawner for 3D GridMap dungeons.
## Scans the level's GridMap for open walkable floor tiles, spawns enemies in
## a fair ring around the player with a glowing 3D SpawnPortal3D telegraph,
## scales waves over time, and applies enemy variants (Shambler / Runner / Brute).

signal wave_changed(wave: int)
signal enemy_spawned(enemy: Node3D)
signal enemy_defeated(total_kills: int)
signal boss_spawned(boss: BossMonster3D)
signal boss_defeated(boss: BossMonster3D)

enum SpawnMode {
	DYNAMIC_AROUND_PLAYER,
	MARKERS_ONLY,
	HYBRID,
}

@export var enemy_scene: PackedScene = preload("res://entities/enemies/zombie/zombie.tscn")
@export var boss_scene: PackedScene = preload("res://entities/enemies/boss/boss_zombie.tscn")
@export var boss_wave_interval: int = 3
@export var spawn_mode: SpawnMode = SpawnMode.DYNAMIC_AROUND_PLAYER

@export_group("Wave Pacing")
@export var initial_burst_count: int = 3
@export var initial_delay: float = 0.8
@export var base_spawn_interval: float = 3.4
@export var min_spawn_interval: float = 1.25
@export var wave_duration: float = 25.0
@export var base_max_active: int = 8
@export var max_active_cap: int = 18
@export var telegraph_duration: float = 0.85

@export_group("Difficulty Scaling")
@export var wave_hp_scale_per_wave: float = 0.15
@export var wave_damage_scale_per_wave: float = 0.08
@export var player_level_hp_scale: float = 0.12
@export var player_level_damage_scale: float = 0.10
@export var wave_xp_scale_per_wave: float = 0.12

@export_group("Spawn Ring")
## Enemies never spawn closer than this to the player.
@export var min_spawn_distance: float = 5.5
## Preferred outer radius around the player (relaxes if dungeon is tighter).
@export var max_spawn_distance: float = 15.0
## Minimum spacing between two newly spawned / existing enemies.
@export var min_enemy_spacing: float = 1.8

var actors_root: Node3D
var marker_container: Node
var gridmap: GridMap

var current_wave: int = 1
var total_kills: int = 0
var active_enemies: Array[Node3D] = []
var active_bosses: Array[BossMonster3D] = []

var _walkable_points: Array[Vector3] = []
var _marker_points: Array[Vector3] = []
var _spawn_timer: float = 0.0
var _wave_timer: float = 0.0
var _pending_spawns: int = 0
var _initial_burst_done: bool = false
var _bosses_spawned_count: int = 0
var _variant_bag: MarbleBag = MarbleBag.new()
var _bag_wave: int = -1
var wave_rng: RandomNumberGenerator = null


func _ready() -> void:
	_collect_spawn_points()
	_spawn_timer = initial_delay


func _physics_process(delta: float) -> void:
	_prune_dead_refs()

	_wave_timer += delta
	if _wave_timer >= wave_duration:
		_wave_timer -= wave_duration
		current_wave += 1
		AudioManager.play_sfx(self, &"wave_start")
		wave_changed.emit(current_wave)
		if boss_wave_interval > 0 and (current_wave % boss_wave_interval) == 0:
			spawn_boss_telegraphed()

	_spawn_timer -= delta
	if _spawn_timer > 0.0:
		return

	if not _initial_burst_done:
		_initial_burst_done = true
		spawn_batch(initial_burst_count)
		_spawn_timer = _current_interval()
		return

	var cap := _current_max_active()
	var live_plus_pending := active_enemies.size() + _pending_spawns
	if live_plus_pending < cap:
		var batch := mini(1 + int(current_wave >= 2) + int(current_wave >= 4), cap - live_plus_pending)
		spawn_batch(batch)

	_spawn_timer = _current_interval()


func get_active_count() -> int:
	_prune_dead_refs()
	return active_enemies.size()


func get_primary_boss() -> BossMonster3D:
	_prune_dead_refs()
	for boss in active_bosses:
		if is_instance_valid(boss) and boss.health and not boss.health.is_dead():
			return boss
	return null


## Telegraphs a dramatic crimson-gold boss summoning portal and materializes a BossMonster3D.
func spawn_boss_telegraphed() -> bool:
	if boss_scene == null:
		return false
	var chosen := _pick_spawn_positions(1)
	if chosen.is_empty():
		var player := _find_player()
		var fallback_pos := (player.global_position + Vector3(0.0, 0.0, -7.5)) if player else Vector3(0.0, 0.05, -6.0)
		chosen.append(fallback_pos)
	var at := chosen[0]
	_pending_spawns += 1
	var parent := actors_root if is_instance_valid(actors_root) else get_parent()
	var portal := SpawnPortal3D.spawn(parent, at, Color(3.6, 0.45, 0.25, 1.0), telegraph_duration * 1.45, 2.35)
	portal.ready_to_spawn.connect(func() -> void:
		_pending_spawns = maxi(_pending_spawns - 1, 0)
		_materialize_boss(at, current_wave, _get_player_level()))
	return true


## Spawns a BossMonster3D immediately (used by tests & scripted boss encounters).
func spawn_boss_now(wave_override: int = -1, level_override: int = -1) -> BossMonster3D:
	if boss_scene == null:
		return null
	var chosen := _pick_spawn_positions(1)
	var at: Vector3
	if not chosen.is_empty():
		at = chosen[0]
	else:
		var player := _find_player()
		at = (player.global_position + Vector3(0.0, 0.0, -6.5)) if player else Vector3(0.0, 0.05, -6.0)
	var w := wave_override if wave_override > 0 else current_wave
	var lvl := level_override if level_override > 0 else _get_player_level()
	return _materialize_boss(at, w, lvl)


func _materialize_boss(at: Vector3, wave: int, player_level: int) -> BossMonster3D:
	if not is_inside_tree() or boss_scene == null:
		return null
	var boss := boss_scene.instantiate() as BossMonster3D
	if boss == null:
		return null

	var parent := actors_root if is_instance_valid(actors_root) else get_parent()
	parent.add_child(boss)
	boss.global_position = at

	var player := _find_player()
	if player:
		var to_player := player.global_position - at
		to_player.y = 0.0
		if to_player.length_squared() > 0.001:
			boss.facing_dir = to_player.normalized()
			boss.model_pivot.rotation.y = atan2(boss.facing_dir.x, boss.facing_dir.z)

	boss.assign_identity(_bosses_spawned_count)
	_bosses_spawned_count += 1

	var wave_steps := float(maxi(wave - 1, 0))
	var level_steps := float(maxi(player_level - 1, 0))
	var dmg_scale := (1.0 + wave_steps * wave_damage_scale_per_wave) * (1.0 + level_steps * player_level_damage_scale)
	var boss_hp := CombatScaling.get_boss_max_health(65.0, wave, player_level)

	boss.attack_damage = roundf(boss.attack_damage * dmg_scale * 10.0) / 10.0
	boss.xp_reward = roundf(boss.xp_reward * (1.0 + wave_steps * 0.35))
	if boss.health:
		boss.health.max_health = boss_hp
		boss.health.reset()
	if is_instance_valid(boss.world_health_bar):
		boss.world_health_bar.configure(boss.health, boss.boss_name)

	var target_scale := Vector3.ONE * boss.boss_scale
	if boss.model_pivot:
		boss.model_pivot.scale = Vector3(target_scale.x * 0.25, 0.08, target_scale.z * 0.25)
		var tween := boss.create_tween()
		tween.tween_property(boss.model_pivot, ^"scale", target_scale, 0.42) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	boss.died.connect(_on_enemy_died)
	boss.boss_died.connect(_on_boss_died)
	active_enemies.append(boss)
	active_bosses.append(boss)
	enemy_spawned.emit(boss)
	boss_spawned.emit(boss)
	return boss


func _on_boss_died(boss: BossMonster3D) -> void:
	active_bosses.erase(boss)
	if is_instance_valid(boss) and is_inside_tree():
		var parent := actors_root if is_instance_valid(actors_root) else get_parent()
		FloorPowerup3D.spawn(parent, boss.global_position, _draw_floor_powerup_kind())
	boss_defeated.emit(boss)


func get_walkable_point_count() -> int:
	return _walkable_points.size()


func get_walkable_points() -> Array[Vector3]:
	return _walkable_points.duplicate()


## Immediately telegraphs and spawns `count` enemies at valid ring positions.
func spawn_batch(count: int) -> int:
	if enemy_scene == null:
		return 0
	var chosen := _pick_spawn_positions(count)
	for pos in chosen:
		_begin_telegraphed_spawn(pos)
	return chosen.size()


func _begin_telegraphed_spawn(at: Vector3) -> void:
	_pending_spawns += 1
	var variant := _roll_variant()
	var portal_color: Color = variant["portal_color"]
	var portal_radius: float = variant["portal_radius"]
	var parent := actors_root if is_instance_valid(actors_root) else get_parent()

	var portal := SpawnPortal3D.spawn(parent, at, portal_color, telegraph_duration, portal_radius)
	portal.ready_to_spawn.connect(func() -> void:
		_pending_spawns = maxi(_pending_spawns - 1, 0)
		_materialize_enemy(at, variant))


func _materialize_enemy(at: Vector3, variant: Dictionary) -> void:
	if not is_inside_tree() or enemy_scene == null:
		return
	var enemy := enemy_scene.instantiate() as Node3D
	if enemy == null:
		return

	var parent := actors_root if is_instance_valid(actors_root) else get_parent()
	parent.add_child(enemy)
	enemy.global_position = at

	# Face the player immediately on emergence
	var player := _find_player()
	if player and enemy is Zombie3D:
		var z := enemy as Zombie3D
		var to_player := player.global_position - at
		to_player.y = 0.0
		if to_player.length_squared() > 0.001:
			z.facing_dir = to_player.normalized()
			z.model_pivot.rotation.y = atan2(z.facing_dir.x, z.facing_dir.z)

	_apply_variant(enemy, variant)

	# Rise cleanly out of the summoning portal
	var target_scale := Vector3.ONE * float(variant["scale"])
	var pivot := enemy.get_node_or_null(^"ModelPivot") as Node3D
	if pivot:
		pivot.scale = Vector3(target_scale.x * 0.25, 0.05, target_scale.z * 0.25)
		var tween := enemy.create_tween()
		tween.tween_property(pivot, ^"scale", target_scale, 0.28) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	if enemy.has_signal(&"died"):
		enemy.died.connect(_on_enemy_died)

	active_enemies.append(enemy)
	enemy_spawned.emit(enemy)


func _roll_variant() -> Dictionary:
	# Per-wave Marble Bag (draw without replacement) eliminates unfair all-Brute spikes
	# while preserving unpredictable spawn order.
	if _bag_wave != current_wave or _variant_bag.is_empty():
		_bag_wave = current_wave
		if current_wave >= 2:
			_variant_bag.set_entries({&"shambler": 4, &"runner": 3, &"brute": 2})
		else:
			_variant_bag.set_entries({&"shambler": 5, &"runner": 3})
		_variant_bag.refill(wave_rng)

	var kind: StringName = _variant_bag.draw(wave_rng)
	if kind == &"brute":
		return {
			"name": "Brute",
			"scale": 1.24,
			"hp_mult": 1.65,
			"speed_mult": 0.85,
			"damage_mult": 1.35,
			"xp_mult": 1.5,
			"tint": Color(0.88, 0.56, 0.52, 1.0),
			"portal_color": Color(3.0, 0.75, 0.55, 1.0),
			"portal_radius": 1.15,
		}
	if kind == &"runner":
		return {
			"name": "Runner",
			"scale": 0.9,
			"hp_mult": 0.75,
			"speed_mult": 1.35,
			"damage_mult": 0.9,
			"xp_mult": 0.9,
			"tint": Color(0.55, 0.92, 0.85, 1.0),
			"portal_color": Color(0.55, 2.5, 2.8, 1.0),
			"portal_radius": 0.82,
		}
	return {
		"name": "Shambler",
		"scale": 1.0,
		"hp_mult": 1.0,
		"speed_mult": 1.0,
		"damage_mult": 1.0,
		"xp_mult": 1.0,
		"tint": Color(0.68, 0.88, 0.62, 1.0),
		"portal_color": Color(0.75, 2.6, 0.85, 1.0),
		"portal_radius": 0.95,
	}


func _apply_variant(enemy: Node3D, variant: Dictionary) -> void:
	if not (enemy is Zombie3D):
		return
	var z := enemy as Zombie3D
	var wave_steps := float(maxi(current_wave - 1, 0))
	var level_steps := float(maxi(_get_player_level() - 1, 0))
	var hp_scale := CombatScaling.get_enemy_hp_multiplier(current_wave, _get_player_level())
	var dmg_scale := (1.0 + wave_steps * wave_damage_scale_per_wave) * (1.0 + level_steps * player_level_damage_scale)
	var wave_xp_scale := 1.0 + wave_steps * wave_xp_scale_per_wave
	z.walk_speed *= float(variant["speed_mult"])
	z.chase_speed *= float(variant["speed_mult"])
	z.attack_damage = roundf(z.attack_damage * float(variant["damage_mult"]) * dmg_scale * 10.0) / 10.0
	z.xp_reward = roundf(z.xp_reward * float(variant.get("xp_mult", 1.0)) * wave_xp_scale)
	z.aggro_range = maxf(z.aggro_range, 16.0)
	z.tint_color = variant["tint"]
	z._apply_tint()
	if z.health:
		z.health.max_health = roundf(z.health.max_health * float(variant["hp_mult"]) * hp_scale)
		z.health.reset()


func _get_player_level() -> int:
	var player := _find_player() as Player3D
	if player != null and player.experience != null:
		return maxi(player.experience.level, 1)
	return 1


func _on_enemy_died(enemy: Node) -> void:
	total_kills += 1
	# Drop a temporary FloorPowerup3D every 8 kills (or from Brutes) via MarbleBag.
	if enemy is Node3D and is_inside_tree() and (total_kills % 8 == 0):
		var parent := actors_root if is_instance_valid(actors_root) else get_parent()
		FloorPowerup3D.spawn(parent, (enemy as Node3D).global_position, _draw_floor_powerup_kind())
	enemy_defeated.emit(total_kills)


var _powerup_bag: MarbleBag = MarbleBag.new()


func _draw_floor_powerup_kind() -> StringName:
	if _powerup_bag.is_empty():
		_powerup_bag.set_entries({&"xp_vacuum": 2, &"frenzy": 2, &"mana_surge": 2, &"shield": 2})
		_powerup_bag.refill(wave_rng)
	return _powerup_bag.draw(wave_rng)


func _collect_spawn_points() -> void:
	_walkable_points.clear()
	_marker_points.clear()

	if is_instance_valid(marker_container):
		for child in marker_container.get_children():
			if child is Marker3D:
				_marker_points.append((child as Marker3D).global_position)

	if gridmap == null:
		var parent := get_parent()
		if parent:
			var maps := parent.find_children("*", "GridMap", true, false)
			if not maps.is_empty():
				gridmap = maps[0] as GridMap

	if gridmap == null or gridmap.mesh_library == null:
		return

	var lib := gridmap.mesh_library
	for cell in gridmap.get_used_cells():
		var item_id := gridmap.get_cell_item(cell)
		if item_id == GridMap.INVALID_CELL_ITEM:
			continue
		var item_name := lib.get_item_name(item_id).to_lower()
		if not _is_walkable_tile(item_name):
			continue
		# Skip tiles with a solid block directly above them.
		if gridmap.get_cell_item(cell + Vector3i.UP) != GridMap.INVALID_CELL_ITEM:
			continue
		var local_pos := gridmap.map_to_local(cell)
		# GridMap has cell_center_y = false in our levels; stand just above floor surface.
		var world_pos := gridmap.to_global(Vector3(local_pos.x, float(cell.y) * gridmap.cell_size.y + 0.05, local_pos.z))
		_walkable_points.append(world_pos)


func _is_walkable_tile(item_name: String) -> bool:
	if item_name.contains("water") or item_name.contains("lava") or item_name.contains("liquid"):
		return false
	return item_name.begins_with("floor_") or item_name.begins_with("plank_bridge")


func _pick_spawn_positions(count: int) -> Array[Vector3]:
	var pool: Array[Vector3] = []
	match spawn_mode:
		SpawnMode.MARKERS_ONLY:
			pool = _marker_points.duplicate()
		SpawnMode.HYBRID:
			pool = _walkable_points.duplicate()
			pool.append_array(_marker_points)
		_:
			pool = _walkable_points.duplicate()
			if pool.is_empty():
				pool = _marker_points.duplicate()

	if pool.is_empty():
		return []

	var player := _find_player()
	var player_pos := player.global_position if player else Vector3.ZERO

	# Primary ring: between min_spawn_distance and max_spawn_distance from player
	var ring: Array[Vector3] = []
	var fallback: Array[Vector3] = []
	for pt in pool:
		var dist := Vector2(pt.x - player_pos.x, pt.z - player_pos.z).length()
		if dist >= min_spawn_distance and dist <= max_spawn_distance:
			ring.append(pt)
		elif dist >= min_spawn_distance * 0.7:
			fallback.append(pt)

	var candidates := ring if not ring.is_empty() else (fallback if not fallback.is_empty() else pool)
	candidates.shuffle()

	var picked: Array[Vector3] = []
	for pt in candidates:
		if picked.size() >= count:
			break
		if _is_spaced_from_others(pt, picked):
			picked.append(pt)
	return picked


func _is_spaced_from_others(pt: Vector3, picked: Array[Vector3]) -> bool:
	var min_sq := min_enemy_spacing * min_enemy_spacing
	for other in picked:
		if pt.distance_squared_to(other) < min_sq:
			return false
	for enemy in active_enemies:
		if is_instance_valid(enemy) and pt.distance_squared_to(enemy.global_position) < min_sq:
			return false
	return true


func _current_interval() -> float:
	return maxf(base_spawn_interval - (current_wave - 1) * 0.35, min_spawn_interval)


func _current_max_active() -> int:
	return mini(base_max_active + (current_wave - 1) * 2, max_active_cap)


func _find_player() -> Node3D:
	var node := get_tree().get_first_node_in_group(&"player")
	return node as Node3D if node is Node3D else null


func _prune_dead_refs() -> void:
	for i in range(active_enemies.size() - 1, -1, -1):
		if not is_instance_valid(active_enemies[i]):
			active_enemies.remove_at(i)
	for i in range(active_bosses.size() - 1, -1, -1):
		if not is_instance_valid(active_bosses[i]):
			active_bosses.remove_at(i)
