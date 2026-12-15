extends Resource
class_name LevelGenConfig
## Authored configuration preset for procedural multi-height 3D GridMap generation.
## Supports both Room-Graph Dungeons/Catacombs and Open Terraced Ruins.

enum GenerationMode {
	DUNGEON_ROOMS,
	TERRACED_RUINS,
}

@export var preset_name: String = "Dungeon"
@export var mode: GenerationMode = GenerationMode.DUNGEON_ROOMS
## Set to 0 to pick a fresh random seed every generation; nonzero is deterministic.
@export var seed_value: int = 0
@export var grid_size: Vector2i = Vector2i(36, 30)
@export var cell_size: Vector3 = Vector3(2.0, 1.0, 2.0)
## Highest elevation tier (0 .. max_height). Each tier rises by cell_size.y.
@export_range(0, 5) var max_height: int = 3
## Biases higher terrain toward North-West (-X, -Z) so cliffs face the isometric camera cleanly.
@export_range(0.0, 1.0) var northwest_bias: float = 0.55

@export_group("Dungeon Rooms Mode")
@export_range(4, 24) var room_count: int = 10
@export var room_min_size: Vector2i = Vector2i(5, 5)
@export var room_max_size: Vector2i = Vector2i(9, 8)
@export_range(1, 3) var corridor_width: int = 2
## Extra connections beyond the Minimum Spanning Tree to guarantee Survivor kiting loops.
@export_range(0.0, 1.0) var extra_loop_ratio: float = 0.35

@export_group("Terraced Ruins Mode")
@export_range(0.02, 0.18) var noise_frequency: float = 0.065
@export_range(1, 6) var smooth_passes: int = 3
@export_range(0.0, 1.0) var ruin_wall_density: float = 0.30
@export_range(-0.6, 0.4) var water_threshold: float = -0.32
@export_range(0.0, 1.0) var accent_density: float = 0.28

@export_group("Assets & Tile Mapping")
@export var mesh_library: MeshLibrary
@export var lighting_scene: PackedScene
@export var tile_floor: String = "floor_stone"
@export var tile_floor_accent: String = "floor_mossy"
@export var tile_floor_runner: String = "floor_runner"
@export var tile_floor_grate: String = "floor_grate"
@export var tile_floor_water: String = ""
@export var tile_bridge: String = "floor_bridge"
@export var tile_altar: String = "floor_altar"
@export var tile_wall_solid: String = "wall_solid"
@export var tile_wall_low: String = "wall_low"
@export var tile_wall_torch: String = ""
@export var tile_wall_low_torch: String = ""
@export var tile_pillar: String = "wall_pillar"
@export var tile_archway: String = "wall_archway"
@export var tile_stairs: String = "stairs_stone"
@export var tile_brazier: String = "prop_brazier"
@export var tile_prop: String = ""
@export var tile_foundation: String = "foundation_block"

@export_group("Lighting Placement")
@export var use_wall_torches: bool = false
@export var light_color: Color = Color(1.0, 0.56, 0.20)
@export var light_energy: float = 2.8
@export var light_range: float = 11.5
@export_range(3, 10) var light_spacing: int = 5
@export var default_camera_size: float = 34.0
