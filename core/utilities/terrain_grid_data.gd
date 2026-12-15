extends RefCounted
class_name TerrainGridData
## 2D logical cell representation storing tile types, discrete elevation tiers,
## and Y-axis rotations before stamping into a Godot 3D GridMap.

enum CellType {
	VOID,
	FLOOR,
	FLOOR_ACCENT,
	FLOOR_RUNNER,
	FLOOR_GRATE,
	WATER,
	BRIDGE,
	WALL_SOLID,
	WALL_LOW,
	WALL_TORCH,
	WALL_LOW_TORCH,
	STAIRS,
	PILLAR,
	ALTAR,
	BRAZIER,
	PROP,
	ARCHWAY,
}

var width: int
var depth: int
var types: PackedInt32Array
var heights: PackedInt32Array
var rotations: PackedInt32Array

var used_seed: int = 0
var spawn_cell: Vector3i = Vector3i.ZERO
var room_centers: Array[Vector3i] = []
var stair_count: int = 0
var height_histogram: Dictionary = {}


func _init(w: int, d: int) -> void:
	width = w
	depth = d
	var total: int = w * d
	types = PackedInt32Array()
	heights = PackedInt32Array()
	rotations = PackedInt32Array()
	types.resize(total)
	heights.resize(total)
	rotations.resize(total)
	types.fill(CellType.VOID)
	heights.fill(0)
	rotations.fill(0)


func in_bounds(x: int, z: int) -> bool:
	return x >= 0 and x < width and z >= 0 and z < depth


func _idx(x: int, z: int) -> int:
	return z * width + x


func get_type(x: int, z: int) -> int:
	if not in_bounds(x, z):
		return CellType.VOID
	return types[_idx(x, z)]


func get_height(x: int, z: int) -> int:
	if not in_bounds(x, z):
		return 0
	return heights[_idx(x, z)]


func get_rot(x: int, z: int) -> int:
	if not in_bounds(x, z):
		return 0
	return rotations[_idx(x, z)]


func set_cell(x: int, z: int, cell_type: int, h: int, rot_deg: int = 0) -> void:
	if not in_bounds(x, z):
		return
	var i: int = _idx(x, z)
	types[i] = cell_type
	heights[i] = h
	rotations[i] = ((rot_deg % 360) + 360) % 360


func set_type(x: int, z: int, cell_type: int) -> void:
	if not in_bounds(x, z):
		return
	types[_idx(x, z)] = cell_type


func set_height(x: int, z: int, h: int) -> void:
	if not in_bounds(x, z):
		return
	heights[_idx(x, z)] = h


func set_rot(x: int, z: int, rot_deg: int) -> void:
	if not in_bounds(x, z):
		return
	rotations[_idx(x, z)] = ((rot_deg % 360) + 360) % 360


func is_walkable(x: int, z: int) -> bool:
	var t: int = get_type(x, z)
	return (
		t == CellType.FLOOR
		or t == CellType.FLOOR_ACCENT
		or t == CellType.FLOOR_RUNNER
		or t == CellType.FLOOR_GRATE
		or t == CellType.BRIDGE
		or t == CellType.STAIRS
		or t == CellType.ALTAR
		or t == CellType.ARCHWAY
	)


func is_flat_walkable(x: int, z: int) -> bool:
	var t: int = get_type(x, z)
	return (
		t == CellType.FLOOR
		or t == CellType.FLOOR_ACCENT
		or t == CellType.FLOOR_RUNNER
		or t == CellType.FLOOR_GRATE
		or t == CellType.BRIDGE
		or t == CellType.ALTAR
		or t == CellType.ARCHWAY
	)


func is_solid_obstacle(x: int, z: int) -> bool:
	var t: int = get_type(x, z)
	return (
		t == CellType.WALL_SOLID
		or t == CellType.WALL_LOW
		or t == CellType.WALL_TORCH
		or t == CellType.WALL_LOW_TORCH
		or t == CellType.PILLAR
		or t == CellType.BRAZIER
		or t == CellType.PROP
	)


## Converts a cardinal uphill direction (dx, dz) into the Y-rotation degrees
## needed for `stairs_stone` (whose default 0 deg ascends toward North -Z).
static func stair_rot_for_uphill(dir: Vector2i) -> int:
	if dir == Vector2i(0, -1):
		return 0    # North (-Z)
	if dir == Vector2i(-1, 0):
		return 90   # West (-X)
	if dir == Vector2i(0, 1):
		return 180  # South (+Z)
	if dir == Vector2i(1, 0):
		return 270  # East (+X)
	return 0


static func uphill_dir_for_stair_rot(rot_deg: int) -> Vector2i:
	match ((rot_deg % 360) + 360) % 360:
		0:
			return Vector2i(0, -1)
		90:
			return Vector2i(-1, 0)
		180:
			return Vector2i(0, 1)
		270:
			return Vector2i(1, 0)
	return Vector2i(0, -1)


func compute_stats() -> void:
	stair_count = 0
	height_histogram.clear()
	for z in range(depth):
		for x in range(width):
			var t: int = get_type(x, z)
			if t == CellType.VOID:
				continue
			if t == CellType.STAIRS:
				stair_count += 1
			if is_walkable(x, z):
				var h: int = get_height(x, z)
				height_histogram[h] = int(height_histogram.get(h, 0)) + 1
