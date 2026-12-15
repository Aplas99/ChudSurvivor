extends RefCounted
class_name DungeonRoomGenerator
## Generates multi-height interconnected dungeon/catacomb layouts using:
## - Rejection-sampled rooms with guaranteed spacing
## - Minimum Spanning Tree + extra loop edges (for Survivor kiting loops)
## - NW-biased discrete elevation tiers relaxed to |dh| <= 1 across every edge
## - Auto-oriented 2-wide staircases, flooded plank crossings, and isometric walls/torches.


class RoomRect:
	var rect: Rect2i
	var height: int = 0

	func _init(r: Rect2i) -> void:
		rect = r

	func center() -> Vector2i:
		return Vector2i(rect.position.x + rect.size.x / 2, rect.position.y + rect.size.y / 2)


static func generate(config: LevelGenConfig, rng: RandomNumberGenerator) -> TerrainGridData:
	var w: int = maxi(16, config.grid_size.x)
	var d: int = maxi(16, config.grid_size.y)
	var grid := TerrainGridData.new(w, d)

	var rooms: Array[RoomRect] = _place_rooms(config, rng, w, d)
	if rooms.is_empty():
		rooms.append(RoomRect.new(Rect2i(w / 2 - 4, d / 2 - 4, 8, 8)))

	var edges: Array[Vector2i] = _build_looped_graph(rooms, config.extra_loop_ratio)
	_assign_room_heights(rooms, edges, config, rng, w, d)

	# Track which room owns each cell (-1 = corridor / empty)
	var room_owner := PackedInt32Array()
	room_owner.resize(w * d)
	room_owner.fill(-1)

	# 1. Carve all rooms at their assigned elevation
	for i in range(rooms.size()):
		var room: RoomRect = rooms[i]
		for z in range(room.rect.position.y, room.rect.end.y):
			for x in range(room.rect.position.x, room.rect.end.x):
				var is_accent: bool = rng.randf() < 0.18
				var ctype: int = TerrainGridData.CellType.FLOOR_ACCENT if is_accent else TerrainGridData.CellType.FLOOR
				grid.set_cell(x, z, ctype, room.height, [0, 90, 180, 270][rng.randi() % 4])
				room_owner[z * w + x] = i

	# 2. Carve looped corridors with automatic staircases whenever room heights differ
	for edge in edges:
		var ra: RoomRect = rooms[edge.x]
		var rb: RoomRect = rooms[edge.y]
		_carve_corridor(grid, room_owner, ra, rb, config, rng)

	# 3. Decorate rooms (pillars, altar, crates, grates, braziers)
	_decorate_rooms(grid, rooms, config, rng)

	# 4. Build isometric-friendly perimeter walls (tall N/W, low S/E) + wall torches
	_build_perimeter_walls(grid, config)

	# 5. Choose spawn room closest to grid center (or lowest central room)
	var best_spawn_idx: int = 0
	var best_dist: float = INF
	var map_center := Vector2(w * 0.5, d * 0.5)
	for i in range(rooms.size()):
		var c: Vector2i = rooms[i].center()
		var dist: float = Vector2(c.x, c.y).distance_to(map_center)
		if dist < best_dist:
			best_dist = dist
			best_spawn_idx = i
		grid.room_centers.append(Vector3i(c.x, rooms[i].height, c.y))

	var sc: Vector2i = rooms[best_spawn_idx].center()
	grid.spawn_cell = Vector3i(sc.x, rooms[best_spawn_idx].height, sc.y)
	# Keep spawn tile clear of obstacles
	if not grid.is_flat_walkable(sc.x, sc.y):
		grid.set_cell(sc.x, sc.y, TerrainGridData.CellType.FLOOR, rooms[best_spawn_idx].height, 0)

	grid.compute_stats()
	return grid


static func _place_rooms(config: LevelGenConfig, rng: RandomNumberGenerator, w: int, d: int) -> Array[RoomRect]:
	var rooms: Array[RoomRect] = []
	var margin: int = 2
	var pad: int = 3
	var max_attempts: int = config.room_count * 25

	for _attempt in range(max_attempts):
		if rooms.size() >= config.room_count:
			break
		var rw: int = rng.randi_range(config.room_min_size.x, config.room_max_size.x)
		var rd: int = rng.randi_range(config.room_min_size.y, config.room_max_size.y)
		if rw + margin * 2 >= w or rd + margin * 2 >= d:
			continue
		var rx: int = rng.randi_range(margin, w - rw - margin)
		var rz: int = rng.randi_range(margin, d - rd - margin)
		var candidate := Rect2i(rx, rz, rw, rd)
		var padded := candidate.grow(pad)

		var overlaps: bool = false
		for existing in rooms:
			if padded.intersects(existing.rect):
				overlaps = true
				break
		if not overlaps:
			rooms.append(RoomRect.new(candidate))

	return rooms


static func _build_looped_graph(rooms: Array[RoomRect], extra_loop_ratio: float) -> Array[Vector2i]:
	var n: int = rooms.size()
	var edges: Array[Vector2i] = []
	if n <= 1:
		return edges

	# Prim's Minimum Spanning Tree
	var in_tree: Array[bool] = []
	in_tree.resize(n)
	in_tree.fill(false)
	in_tree[0] = true

	var edge_set: Dictionary = {}
	for _step in range(n - 1):
		var best_u: int = -1
		var best_v: int = -1
		var best_d: float = INF
		for u in range(n):
			if not in_tree[u]:
				continue
			for v in range(n):
				if in_tree[v]:
					continue
				var dist: float = Vector2(rooms[u].center()).distance_to(Vector2(rooms[v].center()))
				if dist < best_d:
					best_d = dist
					best_u = u
					best_v = v
		if best_u != -1 and best_v != -1:
			in_tree[best_v] = true
			var e := Vector2i(mini(best_u, best_v), maxi(best_u, best_v))
			edges.append(e)
			edge_set[e] = true

	# Add extra short loop edges for kiting
	var candidates: Array[Dictionary] = []
	for u in range(n):
		for v in range(u + 1, n):
			var e := Vector2i(u, v)
			if edge_set.has(e):
				continue
			var dist: float = Vector2(rooms[u].center()).distance_to(Vector2(rooms[v].center()))
			candidates.append({"edge": e, "dist": dist})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["dist"]) < float(b["dist"]))

	var extra_count: int = int(ceil(float(n) * extra_loop_ratio))
	for i in range(mini(extra_count, candidates.size())):
		edges.append(candidates[i]["edge"] as Vector2i)

	return edges


static func _assign_room_heights(
	rooms: Array[RoomRect],
	edges: Array[Vector2i],
	config: LevelGenConfig,
	rng: RandomNumberGenerator,
	w: int,
	d: int
) -> void:
	var max_h: int = maxi(0, config.max_height)
	if max_h == 0 or rooms.size() <= 1:
		return

	var nw_most_idx: int = 0
	var nw_most_score: float = -INF
	var se_most_idx: int = 0
	var se_most_score: float = INF

	for i in range(rooms.size()):
		var c: Vector2i = rooms[i].center()
		# Normalized NW amphitheater gradient: 1.0 at NW (0,0), 0.0 at SE (w,d)
		var nw_grad: float = 1.0 - 0.5 * (float(c.x) / float(w) + float(c.y) / float(d))
		if nw_grad > nw_most_score:
			nw_most_score = nw_grad
			nw_most_idx = i
		if nw_grad < se_most_score:
			se_most_score = nw_grad
			se_most_idx = i
		var blended: float = lerpf(rng.randf(), nw_grad, config.northwest_bias)
		rooms[i].height = clampi(roundi(blended * float(max_h)), 0, max_h)

	# Guarantee visible height variety by anchoring extreme NW and SE rooms
	if rooms.size() >= 3 and nw_most_idx != se_most_idx:
		rooms[nw_most_idx].height = maxi(rooms[nw_most_idx].height, mini(max_h, 2))
		rooms[se_most_idx].height = 0

	# Iteratively relax every connected edge so |h[u] - h[v]| <= 1
	for _iter in range(24):
		var changed: bool = false
		for e in edges:
			var ha: int = rooms[e.x].height
			var hb: int = rooms[e.y].height
			if absi(ha - hb) > 1:
				if ha > hb:
					rooms[e.x].height = ha - 1
				else:
					rooms[e.y].height = hb - 1
				changed = true
		if not changed:
			break


static func _carve_corridor(
	grid: TerrainGridData,
	room_owner: PackedInt32Array,
	ra: RoomRect,
	rb: RoomRect,
	config: LevelGenConfig,
	rng: RandomNumberGenerator
) -> void:
	var a: Vector2i = ra.center()
	var b: Vector2i = rb.center()

	# Build both L-shaped candidate paths and pick the one with fewer height conflicts
	var path_hv: Array[Vector2i] = _make_l_path(a, b, true)
	var path_vh: Array[Vector2i] = _make_l_path(a, b, false)
	var score_hv: int = _score_corridor_path(grid, room_owner, path_hv, ra.height, rb.height)
	var score_vh: int = _score_corridor_path(grid, room_owner, path_vh, ra.height, rb.height)
	var path: Array[Vector2i] = path_hv if score_hv <= score_vh else path_vh

	if path.size() < 2:
		return

	var cw: int = clampi(config.corridor_width, 1, 3)
	var ha: int = ra.height
	var hb: int = rb.height
	var stair_idx: int = -1

	if ha != hb:
		# Find best straight exterior index for the height transition staircase
		var candidates: Array[int] = []
		for i in range(1, path.size() - 1):
			var p_prev: Vector2i = path[i - 1]
			var p_curr: Vector2i = path[i]
			var p_next: Vector2i = path[i + 1]
			var d1: Vector2i = p_curr - p_prev
			var d2: Vector2i = p_next - p_curr
			if d1 != d2:
				continue # Don't place stairs on a 90-degree corner
			if room_owner[p_curr.y * grid.width + p_curr.x] != -1:
				continue # Keep stairs outside room interiors when possible
			if room_owner[p_prev.y * grid.width + p_prev.x] != -1 and room_owner[p_next.y * grid.width + p_next.x] != -1:
				continue
			candidates.append(i)

		if not candidates.is_empty():
			stair_idx = candidates[candidates.size() / 2]
		else:
			# Fallback: any collinear midpoint
			for i in range(1, path.size() - 1):
				if (path[i] - path[i - 1]) == (path[i + 1] - path[i]):
					stair_idx = i
					break

	# Optional flooded water+bridge crossing on a flat exterior corridor segment
	var bridge_idx: int = -1
	if ha == hb and not config.tile_floor_water.is_empty() and not config.tile_bridge.is_empty() and rng.randf() < 0.25:
		var ext: Array[int] = []
		for i in range(2, path.size() - 2):
			if (path[i] - path[i - 1]) == (path[i + 1] - path[i]) and room_owner[path[i].y * grid.width + path[i].x] == -1:
				ext.append(i)
		if ext.size() >= 3:
			bridge_idx = ext[ext.size() / 2]

	for i in range(path.size()):
		var p: Vector2i = path[i]
		var move_dir: Vector2i = (path[i + 1] - p) if i + 1 < path.size() else (p - path[i - 1])
		var perp: Vector2i = Vector2i(-move_dir.y, move_dir.x)
		var is_stair: bool = (i == stair_idx and ha != hb)
		var cell_h: int = ha if (stair_idx == -1 or i < stair_idx) else hb
		if is_stair:
			cell_h = mini(ha, hb)

		for side in range(cw):
			var offset: int = side - (cw / 2)
			var cx: int = p.x + perp.x * offset
			var cz: int = p.y + perp.y * offset
			if not grid.in_bounds(cx, cz):
				continue
			# Don't overwrite existing staircases or room interiors of matching height
			if grid.get_type(cx, cz) == TerrainGridData.CellType.STAIRS:
				continue
			var owner_id: int = room_owner[cz * grid.width + cx]
			if owner_id != -1 and not is_stair:
				continue

			if is_stair:
				var uphill_dir: Vector2i = move_dir if hb > ha else -move_dir
				var srot: int = TerrainGridData.stair_rot_for_uphill(uphill_dir)
				grid.set_cell(cx, cz, TerrainGridData.CellType.STAIRS, cell_h, srot)
			elif bridge_idx != -1 and absi(i - bridge_idx) <= 0:
				# Bridge along move_dir (default bridge spans X -> rot 0 for X, 90 for Z)
				var brot: int = 0 if move_dir.x != 0 else 90
				grid.set_cell(cx, cz, TerrainGridData.CellType.BRIDGE, cell_h, brot)
				# Flank bridge with water tiles on outer sides if void
				for flank in [-1, 1]:
					var wx: int = cx + perp.x * flank
					var wz: int = cz + perp.y * flank
					if grid.in_bounds(wx, wz) and grid.get_type(wx, wz) == TerrainGridData.CellType.VOID:
						grid.set_cell(wx, wz, TerrainGridData.CellType.WATER, cell_h, 0)
			else:
				var runner_rot: int = 0 if move_dir.x != 0 else 90
				var ctype: int = TerrainGridData.CellType.FLOOR_RUNNER if not config.tile_floor_runner.is_empty() else TerrainGridData.CellType.FLOOR
				grid.set_cell(cx, cz, ctype, cell_h, runner_rot)


static func _make_l_path(a: Vector2i, b: Vector2i, horizontal_first: bool) -> Array[Vector2i]:
	var pts: Array[Vector2i] = []
	var cur: Vector2i = a
	pts.append(cur)
	if horizontal_first:
		while cur.x != b.x:
			cur.x += 1 if b.x > cur.x else -1
			pts.append(cur)
		while cur.y != b.y:
			cur.y += 1 if b.y > cur.y else -1
			pts.append(cur)
	else:
		while cur.y != b.y:
			cur.y += 1 if b.y > cur.y else -1
			pts.append(cur)
		while cur.x != b.x:
			cur.x += 1 if b.x > cur.x else -1
			pts.append(cur)
	return pts


static func _score_corridor_path(
	grid: TerrainGridData,
	room_owner: PackedInt32Array,
	path: Array[Vector2i],
	ha: int,
	hb: int
) -> int:
	var penalty: int = 0
	for p in path:
		var t: int = grid.get_type(p.x, p.y)
		if t != TerrainGridData.CellType.VOID:
			var h: int = grid.get_height(p.x, p.y)
			if h != ha and h != hb:
				penalty += 10
		if room_owner[p.y * grid.width + p.x] != -1:
			penalty += 1
	return penalty


static func _decorate_rooms(
	grid: TerrainGridData,
	rooms: Array[RoomRect],
	config: LevelGenConfig,
	rng: RandomNumberGenerator
) -> void:
	var highest_idx: int = 0
	for i in range(rooms.size()):
		if rooms[i].height > rooms[highest_idx].height:
			highest_idx = i

	for i in range(rooms.size()):
		var room: RoomRect = rooms[i]
		var r: Rect2i = room.rect
		var c: Vector2i = room.center()

		# Central rune altar in the highest (boss) room and first room
		if (i == highest_idx or i == 0) and not config.tile_altar.is_empty():
			grid.set_cell(c.x, c.y, TerrainGridData.CellType.ALTAR, room.height, 0)

		# Corner pillars in large rooms (inset by 1 so doorway traffic never blocks)
		if r.size.x >= 7 and r.size.y >= 7 and not config.tile_pillar.is_empty():
			var corners: Array[Vector2i] = [
				Vector2i(r.position.x + 1, r.position.y + 1),
				Vector2i(r.end.x - 2, r.position.y + 1),
				Vector2i(r.position.x + 1, r.end.y - 2),
				Vector2i(r.end.x - 2, r.end.y - 2),
			]
			for cp in corners:
				if grid.is_flat_walkable(cp.x, cp.y):
					grid.set_cell(cp.x, cp.y, TerrainGridData.CellType.PILLAR, room.height, 0)

		# Occasional drainage grate near room center offset
		if not config.tile_floor_grate.is_empty() and rng.randf() < 0.45:
			var gx: int = clampi(c.x + rng.randi_range(-1, 1), r.position.x + 1, r.end.x - 2)
			var gz: int = clampi(c.y + rng.randi_range(-1, 1), r.position.y + 1, r.end.y - 2)
			if grid.get_type(gx, gz) == TerrainGridData.CellType.FLOOR:
				grid.set_cell(gx, gz, TerrainGridData.CellType.FLOOR_GRATE, room.height, 0)

		# Room braziers (when not using wall torches)
		if not config.use_wall_torches and not config.tile_brazier.is_empty():
			var b_spots: Array[Vector2i] = [
				Vector2i(r.position.x, r.position.y),
				Vector2i(r.end.x - 1, r.position.y),
			]
			if r.size.x >= 7:
				b_spots.append(Vector2i(r.end.x - 1, r.end.y - 1))
			for bp in b_spots:
				if grid.is_flat_walkable(bp.x, bp.y) and not _has_adjacent_stair(grid, bp.x, bp.y):
					grid.set_cell(bp.x, bp.y, TerrainGridData.CellType.BRAZIER, room.height, 0)

		# Occasional corner supply crates / props
		if not config.tile_prop.is_empty() and rng.randf() < 0.55:
			var px: int = r.position.x if rng.randf() < 0.5 else r.end.x - 1
			var pz: int = r.position.y if rng.randf() < 0.5 else r.end.y - 1
			if grid.is_flat_walkable(px, pz) and not _has_adjacent_stair(grid, px, pz):
				grid.set_cell(px, pz, TerrainGridData.CellType.PROP, room.height, 0)


static func _has_adjacent_stair(grid: TerrainGridData, x: int, z: int) -> bool:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if grid.get_type(x + d.x, z + d.y) == TerrainGridData.CellType.STAIRS:
			return true
	return false


static func _build_perimeter_walls(grid: TerrainGridData, config: LevelGenConfig) -> void:
	var w: int = grid.width
	var d: int = grid.depth
	var spacing: int = maxi(3, config.light_spacing)

	for z in range(d):
		for x in range(w):
			if grid.get_type(x, z) != TerrainGridData.CellType.VOID:
				continue

			# Check 8-connected neighbors for any interior floor/water tile
			var touches_interior: bool = false
			var max_neighbor_h: int = 0
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					if dx == 0 and dz == 0:
						continue
					var nt: int = grid.get_type(x + dx, z + dz)
					if nt != TerrainGridData.CellType.VOID and not grid.is_solid_obstacle(x + dx, z + dz):
						touches_interior = true
						max_neighbor_h = maxi(max_neighbor_h, grid.get_height(x + dx, z + dz))
			if not touches_interior:
				continue

			# Isometric sightline rule:
			# If interior space is to the South (+Z) or East (+X), this wall is a N/W background wall -> tall WALL_SOLID
			var south_open: bool = _is_interior_open(grid, x, z + 1)
			var east_open: bool = _is_interior_open(grid, x + 1, z)
			var north_open: bool = _is_interior_open(grid, x, z - 1)
			var west_open: bool = _is_interior_open(grid, x - 1, z)
			var se_diag_open: bool = _is_interior_open(grid, x + 1, z + 1)

			var is_background_wall: bool = south_open or east_open or (se_diag_open and not north_open and not west_open)

			if is_background_wall:
				var placed_torch: bool = false
				if config.use_wall_torches and not config.tile_wall_torch.is_empty():
					if south_open and not east_open and grid.get_height(x, z + 1) == max_neighbor_h and (x % spacing == 0):
						grid.set_cell(x, z, TerrainGridData.CellType.WALL_TORCH, max_neighbor_h, 0)
						placed_torch = true
					elif east_open and not south_open and grid.get_height(x + 1, z) == max_neighbor_h and (z % spacing == 0):
						grid.set_cell(x, z, TerrainGridData.CellType.WALL_TORCH, max_neighbor_h, 90)
						placed_torch = true
				if not placed_torch:
					grid.set_cell(x, z, TerrainGridData.CellType.WALL_SOLID, max_neighbor_h, 0)
			else:
				var placed_low_torch: bool = false
				if config.use_wall_torches and not config.tile_wall_low_torch.is_empty():
					if north_open and not west_open and grid.get_height(x, z - 1) == max_neighbor_h and ((x + 2) % (spacing + 1) == 0):
						grid.set_cell(x, z, TerrainGridData.CellType.WALL_LOW_TORCH, max_neighbor_h, 0)
						placed_low_torch = true
				if not placed_low_torch:
					grid.set_cell(x, z, TerrainGridData.CellType.WALL_LOW, max_neighbor_h, 0)


static func _is_interior_open(grid: TerrainGridData, x: int, z: int) -> bool:
	var t: int = grid.get_type(x, z)
	return grid.is_walkable(x, z) or t == TerrainGridData.CellType.WATER
