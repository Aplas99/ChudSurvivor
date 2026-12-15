class_name EnemySpawner
extends Node3D

## Dynamic wave-based enemy spawner for 3D GridMap dungeons.
## Scans the level's GridMap for open walkable floor tiles, spawns enemies in
## a fair ring around the player with a glowing 3D SpawnPortal3D telegraph,
## scales waves over time, and applies enemy variants (Shambler / Runner / Brute).

signal wave_changed(wave: int)
signal enemy_spawned(enemy: Node3D)
signal enemy_defeated(total_kills: int)

enum SpawnMode {
	DYNAMIC_AROUND_PLAYER,
	MARKERS_ONLY,
	HYBRID,
}

@export var enemy_scene: PackedScene = preload("res://entities/enemies/zombie/zombie.tscn")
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

var _walkable_points: Array[Vector3] = []
var _marker_points: Array[Vector3] = []
var _spawn_timer: float = 0.0
var _wave_timer: float = 0.0
var _pending_spawns: int = 0
var _initial_burst_done: bool = false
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


func get_walkable_point_count() -> int:
	return _walkable_points.size()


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
	var wave_hp_scale := 1.0 + (current_wave - 1) * 0.15
	var wave_xp_scale := 1.0 + (current_wave - 1) * 0.12
	z.walk_speed *= float(variant["speed_mult"])
	z.chase_speed *= float(variant["speed_mult"])
	z.attack_damage *= float(variant["damage_mult"])
	z.xp_reward = roundf(z.xp_reward * float(variant.get("xp_mult", 1.0)) * wave_xp_scale)
	z.aggro_range = maxf(z.aggro_range, 16.0)
	z.tint_color = variant["tint"]
	z._apply_tint()
	if z.health:
		z.health.max_health = roundf(z.health.max_health * float(variant["hp_mult"]) * wave_hp_scale)
		z.health.reset()


func _on_enemy_died(_enemy: Node) -> void:
	total_kills += 1
	enemy_defeated.emit(total_kills)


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
