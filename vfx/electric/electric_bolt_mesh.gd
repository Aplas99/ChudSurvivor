class_name ElectricBoltMesh
extends RefCounted

## Procedural 3D lightning bolt generator based on Sprite Fusion's `bolt()` and
## `hop()` algorithms. Subdivides 3D segments via midpoint displacement along
## orthogonal perpendicular axes, recursively spawns forked branches, and builds
## crossed-quad 3D ribbon geometry so bolts read crisply from every isometric
## and orbited camera angle.

const BOLT_SHADER: Shader = preload("res://vfx/electric/electric_bolt.gdshader")


class BoltPath extends RefCounted:
	var points: PackedVector3Array = PackedVector3Array()
	## 1.0 = main trunk, < 1.0 = forked branch.
	var weight: float = 1.0
	## Global reveal start/end range (0..1) used by stepped leader animation.
	var reveal_start: float = 0.0
	var reveal_end: float = 1.0


## Generates a jagged forked 3D bolt from `start` to `end`.
static func generate_bolt(
		start: Vector3,
		end: Vector3,
		jag: float = 0.24,
		forks: float = 0.45,
		weight: float = 1.0,
		depth: int = 0,
		max_depth: int = 2,
		reveal_start: float = 0.0,
		reveal_end: float = 1.0
) -> Array[BoltPath]:
	var out: Array[BoltPath] = []
	var total_len := start.distance_to(end)
	if total_len < 0.02:
		return out

	var pts: Array[Vector3] = [start, end]
	var offset := total_len * jag
	# Target crisp jagged step density (~0.18m-0.25m segments, capped for perf).
	var target_pts := clampi(int(round(2.0 + total_len / 0.22)), 6, 36)

	while pts.size() < target_pts:
		var nxt: Array[Vector3] = [pts[0]]
		for i in range(pts.size() - 1):
			var a := pts[i]
			var b := pts[i + 1]
			var seg := b - a
			var seg_len := seg.length()
			var mid := (a + b) * 0.5
			if seg_len > 0.0001:
				var dir := seg / seg_len
				var ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
				var ortho_u := dir.cross(ref).normalized()
				var ortho_v := dir.cross(ortho_u).normalized()
				mid += ortho_u * randf_range(-offset, offset) + ortho_v * randf_range(-offset, offset)
			nxt.append(mid)
			nxt.append(b)
		pts = nxt
		offset *= 0.52

	var main_path := BoltPath.new()
	main_path.points = PackedVector3Array(pts)
	main_path.weight = weight
	main_path.reveal_start = reveal_start
	main_path.reveal_end = reveal_end
	out.append(main_path)

	if depth < max_depth and pts.size() > 5 and forks > 0.0:
		var chance_denom := maxf(4.0, float(pts.size()) / 6.0)
		var base_chance := forks / float(1 + depth) / chance_denom
		for i in range(2, pts.size() - 3):
			if randf() < base_chance:
				var a := pts[i]
				var b := pts[mini(pts.size() - 1, i + 3)]
				var seg_dir := (b - a)
				if seg_dir.length_squared() < 0.0001:
					continue
				seg_dir = seg_dir.normalized()
				var ref := Vector3.UP if absf(seg_dir.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
				var ortho_u := seg_dir.cross(ref).normalized()
				var ortho_v := seg_dir.cross(ortho_u).normalized()
				var azim := randf_range(0.0, TAU)
				var bend_axis := (ortho_u * cos(azim) + ortho_v * sin(azim)).normalized()
				var bend_angle := randf_range(0.35, 0.9)
				var branch_dir := seg_dir.rotated(bend_axis, bend_angle).normalized()
				var frac := float(i) / float(pts.size() - 1)
				var rem_len := maxf(total_len * (1.0 - frac), total_len * 0.2)
				var branch_len := rem_len * randf_range(0.25, 0.55)
				var branch_rev_start := lerpf(reveal_start, reveal_end, frac)
				var branch_rev_end := minf(reveal_end, branch_rev_start + (reveal_end - reveal_start) * 0.35)
				out.append_array(generate_bolt(
					a,
					a + branch_dir * branch_len,
					jag * 1.1,
					forks,
					weight * 0.55,
					depth + 1,
					max_depth,
					branch_rev_start,
					branch_rev_end
				))

	return out


## Generates an arched "hop" bolt between two points (Sprite Fusion's `hop()`),
## ideal for chain lightning arcs leaping between targets.
static func generate_hop(
		start: Vector3,
		end: Vector3,
		jag: float = 0.2,
		forks: float = 0.35,
		weight: float = 1.0
) -> Array[BoltPath]:
	var dist := start.distance_to(end)
	var mid := (start + end) * 0.5
	mid.x += randf_range(-0.18, 0.18)
	mid.z += randf_range(-0.18, 0.18)
	mid.y = maxf(start.y, end.y) + dist * randf_range(0.18, 0.32)

	var a := generate_bolt(start, mid, jag, forks, weight, 0, 1, 0.0, 0.5)
	var b := generate_bolt(mid, end, jag, forks, weight, 0, 1, 0.5, 1.0)
	if a.is_empty():
		return b
	if b.is_empty():
		return a

	var combined := BoltPath.new()
	combined.weight = weight
	combined.reveal_start = 0.0
	combined.reveal_end = 1.0
	var pts := PackedVector3Array()
	pts.append_array(a[0].points)
	for i in range(1, b[0].points.size()):
		pts.append(b[0].points[i])
	combined.points = pts

	var out: Array[BoltPath] = [combined]
	for i in range(1, a.size()):
		out.append(a[i])
	for i in range(1, b.size()):
		out.append(b[i])
	return out


## Builds one ArrayMesh containing crossed-quad 3D ribbons for all provided BoltPaths.
static func build_mesh(paths: Array[BoltPath], base_half_width: float = 0.11) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	for path in paths:
		var pts := path.points
		var count := pts.size()
		if count < 2:
			continue

		var half_w := base_half_width * (1.0 if path.weight >= 0.85 else clampf(path.weight * 0.85, 0.35, 0.72))
		var col_weight := clampf(path.weight, 0.0, 1.0)

		# Precompute per-point tangents and two orthogonal ribbon side vectors.
		var tangents: Array[Vector3] = []
		tangents.resize(count)
		for i in count:
			var t_vec: Vector3
			if i == 0:
				t_vec = pts[1] - pts[0]
			elif i == count - 1:
				t_vec = pts[count - 1] - pts[count - 2]
			else:
				t_vec = pts[i + 1] - pts[i - 1]
			tangents[i] = t_vec.normalized() if t_vec.length_squared() > 0.00001 else Vector3.UP

		# Build two orthogonal ribbon strips (+90 deg twist) for true 3D readability.
		for plane_idx in 2:
			var base_vert := verts.size()
			var prev_side := Vector3.ZERO
			for i in count:
				var u := float(i) / float(count - 1)
				var rev := lerpf(path.reveal_start, path.reveal_end, u)
				var t_dir := tangents[i]
				var ref := Vector3.UP if absf(t_dir.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
				var side_a := t_dir.cross(ref).normalized()
				var side_b := t_dir.cross(side_a).normalized()
				var side := side_a if plane_idx == 0 else side_b
				if prev_side.length_squared() > 0.0 and side.dot(prev_side) < 0.0:
					side = -side
				prev_side = side

				# Slight width taper on forked branches toward their tips.
				var local_w := half_w if path.weight >= 0.85 else half_w * lerpf(1.0, 0.45, u)
				var c := Color(col_weight, rev, 0.0, 1.0)
				verts.append(pts[i] - side * local_w)
				verts.append(pts[i] + side * local_w)
				uvs.append(Vector2(u, 0.0))
				uvs.append(Vector2(u, 1.0))
				colors.append(c)
				colors.append(c)

			for i in range(count - 1):
				var v := base_vert + i * 2
				indices.append_array([v, v + 1, v + 2, v + 1, v + 3, v + 2])

	var mesh := ArrayMesh.new()
	if verts.is_empty():
		return mesh

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func make_bolt_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = BOLT_SHADER
	return mat
