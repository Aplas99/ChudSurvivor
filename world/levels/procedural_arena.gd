extends Node3D
class_name ProceduralArena
## Interactive procedural multi-height level controller.
## Supports live switching between Room-Graph Dungeons/Catacombs and Open Terraced Ruins,
## plus deterministic or random seed regeneration.

@export var presets: Array[LevelGenConfig] = []
@export var active_preset_index: int = 0
@export var brazier_light_scene: PackedScene

@onready var _lighting_host: Node3D = $LightingHost
@onready var _camera_rig: Node3D = $IsoCameraRig
@onready var _grid_map: GridMap = $ProceduralGridMap
@onready var _lights_parent: Node3D = $PointLights
@onready var _spawn_marker: Marker3D = $PlayerSpawn
@onready var _hud_label: Label = $DebugHUD/PanelContainer/MarginContainer/InfoLabel

var last_data: TerrainGridData
var _current_lighting_scene: PackedScene = null
var _overview_ortho: bool = true


func _ready() -> void:
	if presets.is_empty():
		push_warning("ProceduralArena has no LevelGenConfig presets assigned.")
		return
	active_preset_index = clampi(active_preset_index, 0, presets.size() - 1)
	regenerate(0)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return

	match key.physical_keycode:
		KEY_G, KEY_SPACE:
			regenerate(0)
		KEY_TAB:
			if presets.size() > 1:
				active_preset_index = (active_preset_index + 1) % presets.size()
				regenerate(0)
		KEY_V:
			_overview_ortho = not _overview_ortho
			_apply_camera_mode(presets[active_preset_index])
		KEY_1:
			_switch_preset(0)
		KEY_2:
			_switch_preset(1)
		KEY_3:
			_switch_preset(2)


func _switch_preset(idx: int) -> void:
	if idx >= 0 and idx < presets.size():
		active_preset_index = idx
		regenerate(0)


func regenerate(override_seed: int = 0) -> void:
	if presets.is_empty():
		return
	var cfg: LevelGenConfig = presets[active_preset_index]
	if cfg == null:
		return

	_apply_lighting(cfg.lighting_scene)
	last_data = ProceduralGridMapGenerator.generate(
		cfg,
		_grid_map,
		_lights_parent,
		brazier_light_scene,
		_spawn_marker,
		override_seed
	)

	# Recenter camera on the arena and configure overview vs third-person framing
	if _camera_rig != null:
		_camera_rig.position = Vector3(_spawn_marker.position.x * 0.2, 0.0, _spawn_marker.position.z * 0.2)
		_apply_camera_mode(cfg)

	_update_hud(cfg, last_data)


func _apply_camera_mode(cfg: LevelGenConfig) -> void:
	if _camera_rig == null:
		return
	var cam := _camera_rig.get_node_or_null("YawPivot/PitchPivot/Camera3D") as Camera3D
	if cam == null:
		return
	if _overview_ortho:
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.position = Vector3(0.0, 0.0, 52.0)
		cam.size = cfg.default_camera_size
		if "_target_ortho_size" in _camera_rig:
			_camera_rig.set("_target_ortho_size", cfg.default_camera_size)
	else:
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		cam.fov = 68.0
		cam.position = Vector3(0.0, 0.0, 14.0)
		if "_target_distance" in _camera_rig:
			_camera_rig.set("_target_distance", 14.0)


func _apply_lighting(scene: PackedScene) -> void:
	if scene == null or scene == _current_lighting_scene:
		return
	for child in _lighting_host.get_children():
		child.queue_free()
	var inst := scene.instantiate()
	_lighting_host.add_child(inst)
	_current_lighting_scene = scene


func _update_hud(cfg: LevelGenConfig, data: TerrainGridData) -> void:
	if _hud_label == null or data == null:
		return
	var mode_str: String = "Dungeon Rooms" if cfg.mode == LevelGenConfig.GenerationMode.DUNGEON_ROOMS else "Terraced Ruins"
	var tier_parts: Array[String] = []
	var keys: Array = data.height_histogram.keys()
	keys.sort()
	for k in keys:
		tier_parts.append("y=%d (%d)" % [int(k), int(data.height_histogram[k])])
	var tiers_text: String = ", ".join(tier_parts)

	_hud_label.text = (
		"Preset: %s  [%s]   |   Seed: %d   |   Stairs: %d\n"
		+ "Height Tiers: %s\n"
		+ "[G / Space] New Seed   [1] Dungeon   [2] Catacomb   [3] Terraced Ruins   [V] Ortho/Persp   [WASD / Scroll] Camera"
	) % [cfg.preset_name, mode_str, data.used_seed, data.stair_count, tiers_text]
