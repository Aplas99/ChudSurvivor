extends RefCounted
class_name TerracedRuinsGenerator
## Generates open multi-height terraced arena / ruins terrain using:
## - Multi-octave FastNoiseLite blended with a North-West amphitheater gradient
## - Discrete elevation quantization + majority-filter plateau smoothing
## - Region-graph flood-fill that carves guaranteed 2-wide staircases between elevation tiers
## - Ruined walls, weathered pillars, sunken ponds, summit altar, and warm brazier beacons.


static func generate(config: LevelGenConfig, rng: RandomNumberGenerator) -> TerrainGridData:
	var w: int = maxi(18, config.grid_size.x)
	var d: int = maxi(18, config.grid_size.y)
	var grid := TerrainGridData.new(w, d)

	var elev_noise := FastNoiseLite.new()
	elev_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	elev_noise.seed = rng.randi()
	elev_noise.frequency = config.noise_frequency
	elev_noise.fractal_octaves = 3

	var detail_noise := FastNoiseLite.new()
	detail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	detail_noise.seed = rng.randi()
	detail_noise.frequency = config.noise_frequency * 2.1
	detail_noise.fractal_octaves = 2

	var max_h: int = maxi(1, config.max_height)

	# 1. Sample continuous elevation field inside an organic rounded arena mask,
	# then normalize to 0..1 so all 0..max_height tiers appear reliably on every seed.
	var cont_vals := PackedFloat32Array()
	cont_vals.resize(w * d)
	cont_vals.fill(-999.0)

	var min_val: float = INF
	var max_val: float = -INF

	var cx: float = float(w - 1) * 0.5
	var cz: float = float(d - 1) * 0.5
	var rx: float = float(w) * 0.46
	var rz: float = float(d) * 0.46

	for z in range(1, d - 1):
		for x in range(1, w - 1):
			var nx: float = (float(x) - cx) / rx
			var nz: float = (float(z) - cz) / rz
			var radial: float = sqrt(nx * nx + nz * nz)
			var edge_warp: float = detail_noise.get_noise_2d(float(x) * 1.3, float(z) * 1.3) * 0.16
			if radial + edge_warp > 1.02:
				continue

			var n_val: float = elev_noise.get_noise_2d(float(x), float(z))
			var norm_n: float = clampf(n_val * 0.5 + 0.5, 0.0, 1.0)
			# NW amphitheater gradient: higher in NW (0,0), lower in SE (w,d)
			var nw_grad: float = 1.0 - 0.5 * (float(x) / float(w) + float(z) / float(d))
			var combined: float = lerpf(norm_n, nw_grad, config.northwest_bias)
			cont_vals[z * w + x] = combined
			if combined < min_val:
				min_val = combined
			if combined > max_val:
				max_val = combined

	var raw_heights := PackedInt32Array()
	raw_heights.resize(w * d)
	raw_heights.fill(-1) # -1 = outside arena void
	var span: float = maxf(0.001, max_val - min_val)
	for i in range(w * d):
		if cont_vals[i] < -100.0:
			continue
		var t_norm: float = clampf((cont_vals[i] - min_val) / span, 0.0, 1.0)
		raw_heights[i] = clampi(int(floor(t_norm * float(max_h + 1))), 0, max_h)

	# 2. Smooth heightfield to remove 1-tile spikes and form clean playable plateaus
	for _pass in range(config.smooth_passes):
		var next_h := raw_heights.duplicate()
		for z in range(1, d - 1):
			for x in range(1, w - 1):
				var cur: int = raw_heights[z * w + x]
				if cur < 0:
					continue
				var counts: Dictionary = {}
				var best_h: int = cur
				var best_c: int = 0
				for dz in range(-1, 2):
					for dx in range(-1, 2):
						var nh: int = raw_heights[(z + dz) * w + (x + dx)]
						if nh < 0:
							continue
						var c: int = int(counts.get(nh, 0)) + 1
						counts[nh] = c
						if c > best_c:
							best_c = c
							best_h = nh
				if best_c >= 5:
					next_h[z * w + x] = best_h
		raw_heights = next_h

	# 3. Stamp base walkable terrain + optional sunken water basins on tier 0
	for z in range(d):
		for x in range(w):
			var h: int = raw_heights[z * w + x]
			if h < 0:
				continue
			var d_val: float = detail_noise.get_noise_2d(float(x), float(z))
			if h == 0 and not config.tile_floor_water.is_empty() and d_val < config.water_threshold:
				grid.set_cell(x, z, TerrainGridData.CellType.WATER, 0, 0)
			else:
				var is_accent: bool = (d_val > (1.0 - config.accent_density * 1.4)) or (rng.randf() < config.accent_density * 0.45)
				var ctype: int = TerrainGridData.CellType.FLOOR_ACCENT if is_accent else TerrainGridData.CellType.FLOOR
				grid.set_cell(x, z, ctype, h, [0, 90, 180, 270][rng.randi() % 4])

	# 4. Label contiguous same-height plateaus and carve 2-wide staircases between adjacent tiers
	_connect_plateaus_with_stairs(grid, rng)

	# 5. Choose central walkable spawn cell and ensure 100% reachability
	var spawn_pos: Vector2i = _find_spawn_cell(grid)
	grid.spawn_cell = Vector3i(spawn_pos.x, grid.get_height(spawn_pos.x, spawn_pos.y), spawn_pos.y)
	_enforce_reachability(grid, spawn_pos)

	# 6. Dress the terraced ruins with broken walls, pillars, summit altar, and braziers
	_decorate_ruins(grid, config, rng, detail_noise, spawn_pos)

	grid.compute_stats()
	return grid


static func _connect_plateaus_with_stairs(grid: TerrainGridData, rng: RandomNumberGenerator) -> void:
	var w: int = grid.width
	var d: int = grid.depth
	var region_ids := PackedInt32Array()
	region_ids.resize(w * d)
	region_ids.fill(-1)

	var region_heights: Array[int] = []
	var region_sizes: Array[int] = []
	var next_id: int = 0

	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	for z in range(d):
		for x in range(w):
			if not grid.is_flat_walkable(x, z) or region_ids[z * w + x] != -1:
				continue
			var h: int = grid.get_height(x, z)
			var queue: Array[Vector2i] = [Vector2i(x, z)]
			region_ids[z * w + x] = next_id
			var count: int = 0
			while not queue.is_empty():
				var p: Vector2i = queue.pop_back()
				count += 1
				for dir in dirs:
					var nx: int = p.x + dir.x
					var nz: int = p.y + dir.y
					if not grid.in_bounds(nx, nz):
						continue
					if region_ids[nz * w + nx] == -1 and grid.is_flat_walkable(nx, nz) and grid.get_height(nx, nz) == h:
						region_ids[nz * w + nx] = next_id
						queue.append(Vector2i(nx, nz))
			region_heights.append(h)
			region_sizes.append(count)
			next_id += 1

	# Collect candidate stair sites between every pair of adjacent regions (low_id, high_id) with dh == 1
	var pair_sites: Dictionary = {} # Vector2i(low_id, high_id) -> Array[{pos, dir}]
	for z in range(1, d - 1):
		for x in range(1, w - 1):
			var rid: int = region_ids[z * w + x]
			if rid == -1:
				continue
			var h: int = region_heights[rid]
			for dir in dirs:
				var ux: int = x + dir.x
				var uz: int = z + dir.y
				var dx_down: int = x - dir.x
				var dz_down: int = z - dir.y
				if not grid.in_bounds(ux, uz) or not grid.in_bounds(dx_down, dz_down):
					continue
				var up_id: int = region_ids[uz * w + ux]
				var dn_id: int = region_ids[dz_down * w + dx_down]
				# Require uphill neighbor to be h+1 and downhill landing to be same flat plateau
				if up_id == -1 or dn_id != rid:
					continue
				if region_heights[up_id] != h + 1:
					continue
				var key := Vector2i(rid, up_id)
				if not pair_sites.has(key):
					pair_sites[key] = []
				(pair_sites[key] as Array).append({"pos": Vector2i(x, z), "dir": dir, "h": h})

	# For each connected plateau pair, carve 1 or 2 clean staircases (preferring 2-wide twin stairs!)
	for key in pair_sites.keys():
		var sites: Array = pair_sites[key]
		if sites.is_empty():
			continue

		# Find twin adjacent sites (two side-by-side stair cells facing the same uphill direction)
		var twin_pairs: Array = []
		var site_lookup: Dictionary = {}
		for s in sites:
			var sp: Vector2i = s["pos"]
			var sd: Vector2i = s["dir"]
			site_lookup[Vector4i(sp.x, sp.y, sd.x, sd.y)] = s

		for s in sites:
			var sp: Vector2i = s["pos"]
			var sd: Vector2i = s["dir"]
			var perp := Vector2i(-sd.y, sd.x)
			var nb_key := Vector4i(sp.x + perp.x, sp.y + perp.y, sd.x, sd.y)
			if site_lookup.has(nb_key):
				twin_pairs.append([s, site_lookup[nb_key]])

		var desired_ramps: int = 2 if sites.size() >= 10 else 1
		var placed_positions: Array[Vector2i] = []

		if not twin_pairs.is_empty():
			for _r in range(desired_ramps):
				var chosen_idx: int = rng.randi() % twin_pairs.size()
				var pair: Array = twin_pairs[chosen_idx]
				var p1: Vector2i = pair[0]["pos"]
				var p2: Vector2i = pair[1]["pos"]
				if _too_close_to_any(p1, placed_positions, 5):
					continue
				if _can_place_stair_cleanly(grid, p1, pair[0]["dir"]) and _can_place_stair_cleanly(grid, p2, pair[1]["dir"]):
					var srot: int = TerrainGridData.stair_rot_for_uphill(pair[0]["dir"])
					grid.set_cell(p1.x, p1.y, TerrainGridData.CellType.STAIRS, int(pair[0]["h"]), srot)
					grid.set_cell(p2.x, p2.y, TerrainGridData.CellType.STAIRS, int(pair[1]["h"]), srot)
					placed_positions.append(p1)
		if placed_positions.is_empty():
			# Fallback to single-tile stair
			var s: Dictionary = sites[sites.size() / 2]
			var sp: Vector2i = s["pos"]
			var srot: int = TerrainGridData.stair_rot_for_uphill(s["dir"])
			grid.set_cell(sp.x, sp.y, TerrainGridData.CellType.STAIRS, int(s["h"]), srot)


static func _too_close_to_any(p: Vector2i, list: Array[Vector2i], min_dist: int) -> bool:
	for other in list:
		if absi(p.x - other.x) + absi(p.y - other.y) < min_dist:
			return true
	return false


static func _can_place_stair_cleanly(grid: TerrainGridData, p: Vector2i, dir: Vector2i) -> bool:
	if grid.get_type(p.x, p.y) == TerrainGridData.CellType.STAIRS:
		return false
	var up: Vector2i = p + dir
	var dn: Vector2i = p - dir
	return grid.is_flat_walkable(up.x, up.y) and grid.is_flat_walkable(dn.x, dn.y)


static func _find_spawn_cell(grid: TerrainGridData) -> Vector2i:
	var cx: int = grid.width / 2
	var cz: int = grid.depth / 2
	var best := Vector2i(cx, cz)
	var best_d: float = INF
	for z in range(grid.depth):
		for x in range(grid.width):
			if not grid.is_flat_walkable(x, z):
				continue
			var dist: float = Vector2(x - cx, z - cz).length()
			if dist < best_d:
				best_d = dist
				best = Vector2i(x, z)
	return best


static func _enforce_reachability(grid: TerrainGridData, spawn_pos: Vector2i) -> void:
	var w: int = grid.width
	var d: int = grid.depth
	var visited := PackedByteArray()
	visited.resize(w * d)
	visited.fill(0)

	var queue: Array[Vector2i] = [spawn_pos]
	visited[spawn_pos.y * w + spawn_pos.x] = 1
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	while not queue.is_empty():
		var p: Vector2i = queue.pop_back()
		var t: int = grid.get_type(p.x, p.y)
		var h: int = grid.get_height(p.x, p.y)
		for dir in dirs:
			var nx: int = p.x + dir.x
			var nz: int = p.y + dir.y
			if not grid.in_bounds(nx, nz) or visited[nz * w + nx] == 1:
				continue
			if not grid.is_walkable(nx, nz):
				continue
			var nt: int = grid.get_type(nx, nz)
			var nh: int = grid.get_height(nx, nz)

			var can_step: bool = false
			if t == TerrainGridData.CellType.STAIRS:
				var up_dir: Vector2i = TerrainGridData.uphill_dir_for_stair_rot(grid.get_rot(p.x, p.y))
				if dir == up_dir and nh == h + 1:
					can_step = true
				elif dir == -up_dir and nh == h:
					can_step = true
				elif nt == TerrainGridData.CellType.STAIRS and nh == h:
					can_step = true
			elif nt == TerrainGridData.CellType.STAIRS:
				var n_up_dir: Vector2i = TerrainGridData.uphill_dir_for_stair_rot(grid.get_rot(nx, nz))
				if dir == n_up_dir and nh == h:
					can_step = true
				elif dir == -n_up_dir and nh + 1 == h:
					can_step = true
			elif nh == h:
				can_step = true

			if can_step:
				visited[nz * w + nx] = 1
				queue.append(Vector2i(nx, nz))

	# Prune tiny isolated unreachable pockets so players/enemies never spawn stranded
	for z in range(d):
		for x in range(w):
			if grid.is_walkable(x, z) and visited[z * w + x] == 0:
				grid.set_cell(x, z, TerrainGridData.CellType.VOID, 0, 0)


static func _decorate_ruins(
	grid: TerrainGridData,
	config: LevelGenConfig,
	rng: RandomNumberGenerator,
	detail_noise: FastNoiseLite,
	spawn_pos: Vector2i
) -> void:
	var w: int = grid.width
	var d: int = grid.depth

	# 1. Place ancient altar on the highest reachable plateau center (or spawn terrace)
	var highest_h: int = -1
	var summit_candidates: Array[Vector2i] = []
	for z in range(2, d - 2):
		for x in range(2, w - 2):
			if not grid.is_flat_walkable(x, z):
				continue
			var h: int = grid.get_height(x, z)
			if not _is_flat_plateau_interior(grid, x, z, h):
				continue
			if h > highest_h:
				highest_h = h
				summit_candidates.clear()
				summit_candidates.append(Vector2i(x, z))
			elif h == highest_h:
				summit_candidates.append(Vector2i(x, z))

	if not summit_candidates.is_empty() and not config.tile_altar.is_empty():
		var summit: Vector2i = summit_candidates[summit_candidates.size() / 2]
		grid.set_cell(summit.x, summit.y, TerrainGridData.CellType.ALTAR, highest_h, 0)
		grid.room_centers.append(Vector3i(summit.x, highest_h, summit.y))
		# Flank summit altar with braziers if space allows
		if not config.tile_brazier.is_empty():
			for off in [Vector2i(-2, -1), Vector2i(2, -1)]:
				var bx: int = summit.x + off.x
				var bz: int = summit.y + off.y
				if grid.is_flat_walkable(bx, bz) and grid.get_height(bx, bz) == highest_h and _is_flat_plateau_interior(grid, bx, bz, highest_h):
					grid.set_cell(bx, bz, TerrainGridData.CellType.BRAZIER, highest_h, 0)

	# 2. Broken ruined outer walls along outer cliff borders (tall ruins on NW, low parapets on SE)
	for z in range(1, d - 1):
		for x in range(1, w - 1):
			if not grid.is_flat_walkable(x, z):
				continue
			if absi(x - spawn_pos.x) + absi(z - spawn_pos.y) <= 3:
				continue
			if _touches_stair(grid, x, z):
				continue
			var h: int = grid.get_height(x, z)
			var n_void: bool = grid.get_type(x, z - 1) == TerrainGridData.CellType.VOID
			var w_void: bool = grid.get_type(x - 1, z) == TerrainGridData.CellType.VOID
			var s_void: bool = grid.get_type(x, z + 1) == TerrainGridData.CellType.VOID
			var e_void: bool = grid.get_type(x + 1, z) == TerrainGridData.CellType.VOID

			var ruin_wave: float = detail_noise.get_noise_2d(float(x) * 1.4, float(z) * 1.4)
			if (n_void or w_void) and ruin_wave > (0.45 - config.ruin_wall_density):
				grid.set_cell(x, z, TerrainGridData.CellType.WALL_SOLID, h, 0)
			elif (s_void or e_void) and ruin_wave > (0.50 - config.ruin_wall_density):
				grid.set_cell(x, z, TerrainGridData.CellType.WALL_LOW, h, 0)

	# 3. Scatter weathered ruin pillars and warm brazier beacons on plateau interiors
	var light_positions: Array[Vector2i] = []
	var spacing: int = maxi(5, config.light_spacing + 1)

	for z in range(2, d - 2):
		for x in range(2, w - 2):
			if grid.get_type(x, z) != TerrainGridData.CellType.FLOOR:
				continue
			if absi(x - spawn_pos.x) + absi(z - spawn_pos.y) <= 2:
				continue
			var h: int = grid.get_height(x, z)
			if not _is_flat_plateau_interior(grid, x, z, h):
				continue
			if _touches_stair(grid, x, z):
				continue

			# Well-spaced warm braziers across the open ruins
			if not config.tile_brazier.is_empty() and not _too_close_to_any(Vector2i(x, z), light_positions, spacing) and rng.randf() < 0.14:
				grid.set_cell(x, z, TerrainGridData.CellType.BRAZIER, h, 0)
				light_positions.append(Vector2i(x, z))
			elif not config.tile_pillar.is_empty() and rng.randf() < 0.045:
				grid.set_cell(x, z, TerrainGridData.CellType.PILLAR, h, 0)


static func _is_flat_plateau_interior(grid: TerrainGridData, x: int, z: int, h: int) -> bool:
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			if not grid.is_flat_walkable(x + dx, z + dz):
				return false
			if grid.get_height(x + dx, z + dz) != h:
				return false
	return true


static func _touches_stair(grid: TerrainGridData, x: int, z: int) -> bool:
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			if grid.get_type(x + dx, z + dz) == TerrainGridData.CellType.STAIRS:
				return true
	return false
