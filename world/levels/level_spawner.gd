class_name LevelSpawner
extends Node3D

## Spawns the player (Female or Male Ranger) at PlayerSpawn, attaches a dynamic
## wave-based EnemySpawner (using walkable GridMap tiles + SpawnPortal3D
## telegraphs), binds CardDraftOverlay, PlayerHud (+ StatsOverlay), and the
## Escape-key PauseMenu, and lets you press C in-game to swap Female/Male while
## preserving HP, MP, XP, and collected cards.

@export var player_scene: PackedScene = preload("res://entities/player/player.tscn")
@export var player_male_scene: PackedScene = preload("res://entities/player/player_male.tscn")
@export_enum("Female", "Male") var starting_character: int = 0
@export var enemy_scene: PackedScene = preload("res://entities/enemies/zombie/zombie.tscn")
@export var spawn_mode: EnemySpawner.SpawnMode = EnemySpawner.SpawnMode.DYNAMIC_AROUND_PLAYER
@export var player_spawn_path: NodePath = ^"PlayerSpawn"
@export var enemy_spawns_path: NodePath = ^"EnemySpawns"
@export var camera_rig_path: NodePath = ^"IsoCameraRig"
@export var snap_camera_to_player: bool = true
@export var spawn_hud: bool = true
@export var enable_card_draft: bool = true
@export var enable_pause_menu: bool = true
@export var enable_dev_menu: bool = true

var player: Player3D
var enemy_spawner: EnemySpawner
var spawned_enemies: Array[Node3D] = []
var hud: PlayerHud
var card_draft: CardDraftOverlay
var pause_menu: PauseMenu
var dev_menu: DevMenu
var run_rng: RunRng = RunRng.new()

var _actors_root: Node3D
var _using_male: bool = false


func _ready() -> void:
	_actors_root = get_node_or_null(^"Actors") as Node3D
	if _actors_root == null:
		_actors_root = Node3D.new()
		_actors_root.name = "Actors"
		add_child(_actors_root)

	_using_male = starting_character == 1
	_spawn_player(_actors_root)
	_setup_enemy_spawner()

	if spawn_hud:
		hud = PlayerHud.new()
		hud.name = "PlayerHud"
		hud.player = player
		hud.spawner = enemy_spawner
		add_child(hud)

	if enable_card_draft:
		card_draft = CardDraftOverlay.new()
		card_draft.name = "CardDraftOverlay"
		add_child(card_draft)
		if card_draft.card_pool:
			card_draft.card_pool.draft_rng = run_rng.draft_rng
		card_draft.bind_player(player)

	_spawn_relic_shrines()

	if enable_pause_menu:
		pause_menu = PauseMenu.new()
		pause_menu.name = "PauseMenu"
		pause_menu.card_draft = card_draft
		pause_menu.swap_character_requested.connect(swap_player_character)
		add_child(pause_menu)

	if enable_dev_menu:
		dev_menu = DevMenu.new()
		dev_menu.name = "DevMenu"
		dev_menu.bind_level(self)
		add_child(dev_menu)
		if is_instance_valid(pause_menu):
			pause_menu.dev_menu = dev_menu


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.physical_keycode == KEY_C:
			swap_player_character()


func swap_player_character() -> void:
	if player_scene == null or player_male_scene == null:
		return
	var saved_transform := Transform3D.IDENTITY
	var saved_facing := Vector3.BACK
	var saved_hp := -1.0
	var saved_mp := -1.0
	var saved_xp: Dictionary = {}
	var saved_cards: Array[CardData] = []
	var saved_infusions: Dictionary = {}
	var saved_relics: Array[RelicData] = []
	var saved_powerups: Dictionary = {}

	if is_instance_valid(player):
		saved_transform = player.global_transform
		saved_facing = player.facing_dir
		if player.health:
			saved_hp = player.health.current_health
		if player.mana:
			saved_mp = player.mana.current_mana
		if player.experience:
			saved_xp = player.experience.export_state()
		if player.cards:
			saved_cards = player.cards.export_cards()
			saved_infusions = player.cards.export_infusions()
		if player.relics:
			saved_relics = player.relics.export_relics()
		if player.powerups:
			saved_powerups = player.powerups.export_state()
		player.remove_from_group(&"player")
		player.queue_free()

	_using_male = not _using_male
	var next_scene := player_male_scene if _using_male else player_scene
	var next_player := next_scene.instantiate() as Player3D
	if next_player == null:
		return

	_actors_root.add_child(next_player)
	next_player.global_transform = saved_transform
	next_player.facing_dir = saved_facing
	next_player.model_pivot.rotation.y = atan2(saved_facing.x, saved_facing.z)

	if next_player.experience and not saved_xp.is_empty():
		next_player.experience.import_state(saved_xp)
	if next_player.relics and not saved_relics.is_empty():
		next_player.relics.import_relics(saved_relics)
	if next_player.powerups and not saved_powerups.is_empty():
		next_player.powerups.import_state(saved_powerups)
	if next_player.cards and not saved_cards.is_empty():
		next_player.cards.import_cards(saved_cards)
	if next_player.cards and not saved_infusions.is_empty():
		next_player.cards.import_infusions(saved_infusions)
	if saved_hp > 0.0 and next_player.health:
		next_player.health.current_health = minf(saved_hp, next_player.health.max_health)
	if saved_mp >= 0.0 and next_player.mana:
		next_player.mana.current_mana = minf(saved_mp, next_player.mana.max_mana)

	player = next_player
	var cam_rig := get_node_or_null(camera_rig_path) as IsoCameraRig
	if cam_rig != null:
		cam_rig.follow_target = player
	if is_instance_valid(hud):
		hud.player = player
	if is_instance_valid(card_draft):
		card_draft.bind_player(player)


func _spawn_player(parent_node: Node) -> void:
	var chosen := player_male_scene if _using_male else player_scene
	if chosen == null:
		chosen = player_scene
	if chosen == null:
		return
	var spawn := get_node_or_null(player_spawn_path) as Node3D
	var instance := chosen.instantiate() as Player3D
	if instance == null:
		return

	parent_node.add_child(instance)
	if spawn != null:
		instance.global_transform = spawn.global_transform
	player = instance

	var cam_rig := get_node_or_null(camera_rig_path) as IsoCameraRig
	if cam_rig != null:
		cam_rig.follow_target = player
		if snap_camera_to_player:
			cam_rig.snap_to_target()


func _setup_enemy_spawner() -> void:
	enemy_spawner = get_node_or_null(^"EnemySpawner") as EnemySpawner
	if enemy_spawner == null:
		enemy_spawner = EnemySpawner.new()
		enemy_spawner.name = "EnemySpawner"
		enemy_spawner.enemy_scene = enemy_scene
		enemy_spawner.spawn_mode = spawn_mode
		enemy_spawner.actors_root = _actors_root
		enemy_spawner.marker_container = get_node_or_null(enemy_spawns_path)
		enemy_spawner.wave_rng = run_rng.wave_rng
		add_child(enemy_spawner)
	else:
		enemy_spawner.actors_root = _actors_root
		enemy_spawner.wave_rng = run_rng.wave_rng
		if enemy_spawner.marker_container == null:
			enemy_spawner.marker_container = get_node_or_null(enemy_spawns_path)

	enemy_spawner.enemy_spawned.connect(func(enemy: Node3D) -> void:
		spawned_enemies.append(enemy))


func _spawn_relic_shrines(shrine_count: int = 2) -> void:
	if enemy_spawner == null or shrine_count <= 0:
		return
	var pts := enemy_spawner.get_walkable_points()
	if pts.is_empty():
		return
	var origin := player.global_position if is_instance_valid(player) else Vector3.ZERO
	var far_pts: Array[Vector3] = []
	for pt in pts:
		if Vector2(pt.x - origin.x, pt.z - origin.z).length() >= 7.0:
			far_pts.append(pt)
	var pool := far_pts if not far_pts.is_empty() else pts
	var picked: Array[Vector3] = []
	for _attempt in 40:
		if picked.size() >= shrine_count:
			break
		var idx := run_rng.map_rng.randi_range(0, pool.size() - 1)
		var cand := pool[idx]
		var too_close := false
		for other in picked:
			if cand.distance_squared_to(other) < 64.0:
				too_close = true
				break
		if not too_close:
			picked.append(cand)
	for pos in picked:
		var shrine := RelicShrine3D.spawn(_actors_root, pos)
		if shrine:
			shrine.opened.connect(_on_relic_shrine_opened)


func _on_relic_shrine_opened(_shrine: RelicShrine3D, target_player: Player3D) -> void:
	var offer := RelicLoadoutComponent.roll_relic_offer(3, run_rng.draft_rng)
	if offer.is_empty():
		return
	if is_instance_valid(card_draft):
		card_draft.queue_relic_draft(offer)
	elif is_instance_valid(target_player) and target_player.relics:
		target_player.relics.add_relic(offer[0])
