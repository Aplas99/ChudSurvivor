extends RefCounted
class_name ProceduralGridMapGenerator
## Orchestrates multi-height procedural level generation (Room-Graph Dungeons
## or Open Terraced Ruins) and stamps the resulting TerrainGridData into a GridMap.


static func generate(
	config: LevelGenConfig,
	grid_map: GridMap,
	lights_parent: Node3D = null,
	brazier_light_scene: PackedScene = null,
	spawn_marker: Marker3D = null,
	override_seed: int = 0
) -> TerrainGridData:
	assert(config != null, "ProceduralGridMapGenerator.generate requires a LevelGenConfig.")
	assert(grid_map != null, "ProceduralGridMapGenerator.generate requires a GridMap.")

	var rng := RandomNumberGenerator.new()
	var seed_to_use: int = override_seed if override_seed != 0 else config.seed_value
	if seed_to_use == 0:
		rng.randomize()
		seed_to_use = absi(rng.randi()) % 899999 + 100000
	rng.seed = seed_to_use

	var data: TerrainGridData
	match config.mode:
		LevelGenConfig.GenerationMode.DUNGEON_ROOMS:
			data = DungeonRoomGenerator.generate(config, rng)
		LevelGenConfig.GenerationMode.TERRACED_RUINS:
			data = TerracedRuinsGenerator.generate(config, rng)
		_:
			data = DungeonRoomGenerator.generate(config, rng)

	data.used_seed = seed_to_use
	stamp_to_gridmap(data, config, grid_map, lights_parent, brazier_light_scene, spawn_marker)
	return data


static func stamp_to_gridmap(
	data: TerrainGridData,
	config: LevelGenConfig,
	grid_map: GridMap,
	lights_parent: Node3D = null,
	brazier_light_scene: PackedScene = null,
	spawn_marker: Marker3D = null
) -> void:
	grid_map.clear()
	if config.mesh_library != null:
		grid_map.mesh_library = config.mesh_library
	grid_map.cell_size = config.cell_size
	grid_map.cell_center_x = true
	grid_map.cell_center_y = false
	grid_map.cell_center_z = true

	if lights_parent != null:
		for child in lights_parent.get_children():
			child.queue_free()

	var mesh_lib: MeshLibrary = grid_map.mesh_library
	if mesh_lib == null:
		push_error("ProceduralGridMapGenerator: GridMap has no MeshLibrary assigned.")
		return

	var name_to_id: Dictionary = {}
	for id in mesh_lib.get_item_list():
		name_to_id[mesh_lib.get_item_name(id)] = id

	var rot_map: Dictionary = {
		0: grid_map.get_orthogonal_index_from_basis(Basis.IDENTITY),
		90: grid_map.get_orthogonal_index_from_basis(Basis(Vector3.UP, deg_to_rad(90.0))),
		180: grid_map.get_orthogonal_index_from_basis(Basis(Vector3.UP, deg_to_rad(180.0))),
		270: grid_map.get_orthogonal_index_from_basis(Basis(Vector3.UP, deg_to_rad(270.0))),
	}

	var foundation_id: int = _resolve_id(name_to_id, config.tile_foundation, config.tile_wall_solid)
	var ox: int = -int(floor(float(data.width) * 0.5))
	var oz: int = -int(floor(float(data.depth) * 0.5))

	var light_index: int = 0
	var max_lights: int = 22 # Cap dynamic shadow-casting point lights for smooth Forward+ perf

	for z in range(data.depth):
		for x in range(data.width):
			var ctype: int = data.get_type(x, z)
			if ctype == TerrainGridData.CellType.VOID:
				continue

			var h: int = data.get_height(x, z)
			var rot_deg: int = data.get_rot(x, z)
			var orient: int = int(rot_map.get(rot_deg, rot_map[0]))
			var gx: int = x + ox
			var gz: int = z + oz

			# 1. Stack solid foundation blocks beneath any elevated tile (y = 0 .. h-1)
			if foundation_id != -1 and h > 0:
				for y_below in range(h):
					grid_map.set_cell_item(Vector3i(gx, y_below, gz), foundation_id, int(rot_map[0]))

			# 2. Resolve and stamp the surface tile at y = h
			var item_id: int = _cell_type_to_id(ctype, config, name_to_id)
			if item_id != -1:
				var cell := Vector3i(gx, h, gz)
				grid_map.set_cell_item(cell, item_id, orient)

				# 3. Spawn flickering point lights on braziers and wall torches
				if lights_parent != null and light_index < max_lights:
					var l_offset: Vector3 = _light_offset_for(ctype, rot_deg)
					if l_offset != Vector3.INF:
						_spawn_light(
							lights_parent,
							brazier_light_scene,
							grid_map.map_to_local(cell) + l_offset,
							config,
							light_index
						)
						light_index += 1

	# Position spawn marker
	if spawn_marker != null:
		var sc := Vector3i(data.spawn_cell.x + ox, data.spawn_cell.y, data.spawn_cell.z + oz)
		spawn_marker.position = grid_map.map_to_local(sc) + Vector3(0.0, 0.05, 0.0)


static func _resolve_id(name_to_id: Dictionary, primary: String, fallback: String = "") -> int:
	if not primary.is_empty() and name_to_id.has(primary):
		return int(name_to_id[primary])
	if not fallback.is_empty() and name_to_id.has(fallback):
		return int(name_to_id[fallback])
	return -1


static func _cell_type_to_id(ctype: int, cfg: LevelGenConfig, n2i: Dictionary) -> int:
	match ctype:
		TerrainGridData.CellType.FLOOR:
			return _resolve_id(n2i, cfg.tile_floor)
		TerrainGridData.CellType.FLOOR_ACCENT:
			return _resolve_id(n2i, cfg.tile_floor_accent, cfg.tile_floor)
		TerrainGridData.CellType.FLOOR_RUNNER:
			return _resolve_id(n2i, cfg.tile_floor_runner, cfg.tile_floor)
		TerrainGridData.CellType.FLOOR_GRATE:
			return _resolve_id(n2i, cfg.tile_floor_grate, cfg.tile_floor)
		TerrainGridData.CellType.WATER:
			return _resolve_id(n2i, cfg.tile_floor_water, cfg.tile_floor_accent)
		TerrainGridData.CellType.BRIDGE:
			return _resolve_id(n2i, cfg.tile_bridge, cfg.tile_floor)
		TerrainGridData.CellType.WALL_SOLID:
			return _resolve_id(n2i, cfg.tile_wall_solid)
		TerrainGridData.CellType.WALL_LOW:
			return _resolve_id(n2i, cfg.tile_wall_low, cfg.tile_wall_solid)
		TerrainGridData.CellType.WALL_TORCH:
			return _resolve_id(n2i, cfg.tile_wall_torch, cfg.tile_wall_solid)
		TerrainGridData.CellType.WALL_LOW_TORCH:
			return _resolve_id(n2i, cfg.tile_wall_low_torch, cfg.tile_wall_low)
		TerrainGridData.CellType.STAIRS:
			return _resolve_id(n2i, cfg.tile_stairs, cfg.tile_floor)
		TerrainGridData.CellType.PILLAR:
			return _resolve_id(n2i, cfg.tile_pillar, cfg.tile_floor)
		TerrainGridData.CellType.ALTAR:
			return _resolve_id(n2i, cfg.tile_altar, cfg.tile_floor)
		TerrainGridData.CellType.BRAZIER:
			return _resolve_id(n2i, cfg.tile_brazier, cfg.tile_floor)
		TerrainGridData.CellType.PROP:
			return _resolve_id(n2i, cfg.tile_prop, cfg.tile_floor)
		TerrainGridData.CellType.ARCHWAY:
			return _resolve_id(n2i, cfg.tile_archway, cfg.tile_floor)
	return -1


static func _light_offset_for(ctype: int, rot_deg: int) -> Vector3:
	match ctype:
		TerrainGridData.CellType.BRAZIER:
			return Vector3(0.0, 1.55, 0.0)
		TerrainGridData.CellType.WALL_TORCH:
			match rot_deg:
				0:
					return Vector3(0.0, 2.18, 1.72)
				90:
					return Vector3(1.72, 2.18, 0.0)
				180:
					return Vector3(0.0, 2.18, -1.72)
				270:
					return Vector3(-1.72, 2.18, 0.0)
		TerrainGridData.CellType.WALL_LOW_TORCH:
			match rot_deg:
				0:
					return Vector3(0.0, 1.48, -1.66)
				90:
					return Vector3(-1.66, 1.48, 0.0)
	return Vector3.INF


static func _spawn_light(
	parent: Node3D,
	scene: PackedScene,
	world_pos: Vector3,
	config: LevelGenConfig,
	index: int
) -> void:
	var light: OmniLight3D
	if scene != null:
		light = scene.instantiate() as OmniLight3D
	else:
		light = OmniLight3D.new()
	light.name = "ProcLight_%02d" % (index + 1)
	light.position = world_pos
	light.light_color = config.light_color
	light.light_energy = config.light_energy
	if "base_energy" in light:
		light.set("base_energy", config.light_energy)
	light.omni_range = config.light_range
	light.omni_attenuation = 1.35
	light.shadow_enabled = true
	light.shadow_bias = 0.08
	parent.add_child(light)
