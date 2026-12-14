extends SceneTree
## Builds a complete Godot 4 3D isometric GridMap level, MeshLibrary, source tile scene,
## procedural StandardMaterial3D library, environment/lighting, and camera rig from a JSON spec.
##
## Usage:
##   godot --headless --path <project_dir> --script <this_script> -- --spec <path/to/spec.json>

var mats: Dictionary = {}
var mat_dir := "res://assets/materials/"
var mesh_lib_dir := "res://world/mesh_libraries/"
var env_dir := "res://world/environment/"
var cam_dir := "res://core/camera/"
var prop_dir := "res://world/props/"
var level_dir := "res://world/levels/"
var cell_size := Vector3(2.0, 1.0, 2.0)


func _init() -> void:
	var spec_path := _parse_arg("--spec")
	if spec_path.is_empty():
		push_error("Missing required argument: --spec <path/to/spec.json>")
		quit(1)
		return

	var spec := _load_json(spec_path)
	if spec.is_empty():
		quit(1)
		return

	var map_name: String = str(spec.get("map_name", "generated_map")).to_snake_case()
	var theme: String = str(spec.get("theme", map_name)).to_snake_case()
	var cs_arr: Array = spec.get("cell_size", [2.0, 1.0, 2.0])
	cell_size = Vector3(float(cs_arr[0]), float(cs_arr[1]), float(cs_arr[2]))
	mat_dir = "res://assets/materials/%s/" % theme

	print("=== Building Godot 3D TileMap '%s' (theme: %s) ===" % [map_name, theme])
	_ensure_dirs()
	_create_materials(spec.get("materials", {}), theme)
	var tile_defs := _build_tile_definitions(spec.get("tiles", []))
	_save_tile_source_scene(tile_defs, theme)
	var mesh_lib := _save_mesh_library(tile_defs, theme)
	var lighting_path := _save_environment_and_lighting(spec.get("environment", {}), theme)
	var cam_path := _ensure_camera_rig(spec.get("camera", {}))
	var brazier_light_path := _ensure_brazier_light_prop()
	var level_path := _save_level_scene(spec, map_name, mesh_lib, lighting_path, cam_path, brazier_light_path)

	if bool(spec.get("set_main_scene", false)):
		ProjectSettings.set_setting("application/run/main_scene", level_path)
		ProjectSettings.save()
		print("Updated project.godot run/main_scene -> ", level_path)

	print("=== Done! Generated %s cleanly. ===" % level_path)
	quit(0)


func _parse_arg(flag: String) -> String:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == flag and i + 1 < args.size():
			return args[i + 1]
		if args[i].begins_with(flag + "="):
			return args[i].substr(flag.length() + 1)
	return ""


func _load_json(path: String) -> Dictionary:
	var resolved := path
	if not FileAccess.file_exists(resolved):
		resolved = ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(resolved):
		push_error("Spec file not found: %s" % path)
		return {}
	var text := FileAccess.get_file_as_string(resolved)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Invalid JSON spec (root must be an Object): %s" % path)
		return {}
	return parsed as Dictionary


func _ensure_dirs() -> void:
	for dir_path in [mat_dir, mesh_lib_dir, env_dir, cam_dir, prop_dir, level_dir]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))


func _vec3(arr: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if typeof(arr) == TYPE_ARRAY and (arr as Array).size() >= 3:
		var a := arr as Array
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


func _color(val: Variant, fallback: Color = Color.WHITE) -> Color:
	if typeof(val) == TYPE_STRING:
		return Color.html(val as String)
	if typeof(val) == TYPE_ARRAY and (val as Array).size() >= 3:
		var a := val as Array
		return Color(float(a[0]), float(a[1]), float(a[2]), float(a[3]) if a.size() >= 4 else 1.0)
	return fallback


func _make_noise_normal(freq: float, bump: float, seed_val: int) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = freq
	noise.fractal_octaves = 3
	noise.seed = seed_val

	var tex := NoiseTexture2D.new()
	tex.width = 128
	tex.height = 128
	tex.seamless = true
	tex.as_normal_map = true
	tex.bump_strength = bump
	tex.noise = noise
	return tex


func _create_materials(mat_specs: Dictionary, theme: String) -> void:
	var seed_counter: int = absi(theme.hash()) % 1000 + 11
	for key in mat_specs.keys():
		var cfg: Dictionary = mat_specs[key]
		var mat := StandardMaterial3D.new()
		mat.albedo_color = _color(cfg.get("color", "#666666"))
		mat.roughness = float(cfg.get("roughness", 0.85))
		mat.metallic = float(cfg.get("metallic", 0.0))

		var normal_scale := float(cfg.get("normal_scale", 0.4))
		if normal_scale > 0.0:
			var freq := float(cfg.get("noise_freq", 0.08))
			var bump := float(cfg.get("bump_strength", 3.5))
			mat.normal_enabled = true
			mat.normal_texture = _make_noise_normal(freq, bump, seed_counter)
			mat.normal_scale = normal_scale
			mat.uv1_triplanar = true
			mat.uv1_world_triplanar = false
			var uv_s := float(cfg.get("uv_scale", 0.75))
			mat.uv1_scale = Vector3(uv_s, uv_s, uv_s)

		if cfg.has("emission"):
			mat.emission_enabled = true
			mat.emission = _color(cfg["emission"])
			mat.emission_energy_multiplier = float(cfg.get("emission_energy", 2.0))

		var file_path := "%smat_%s.tres" % [mat_dir, str(key).to_snake_case()]
		var err := ResourceSaver.save(mat, file_path)
		if err != OK:
			push_error("Failed saving material %s: %d" % [file_path, err])
		mats[str(key)] = ResourceLoader.load(file_path) as StandardMaterial3D
		seed_counter += 17

	if mats.is_empty():
		var fallback := StandardMaterial3D.new()
		fallback.albedo_color = Color(0.5, 0.5, 0.55)
		mats["default"] = fallback


func _get_mat(key: String) -> StandardMaterial3D:
	if mats.has(key):
		return mats[key]
	if mats.has("floor"):
		return mats["floor"]
	return mats.values()[0]


func _box(mat_key: String, center: Vector3, size: Vector3, rot: Vector3 = Vector3.ZERO) -> Dictionary:
	return {"mat": mat_key, "type": "box", "pos": center, "size": size, "rot": rot}


func _cyl(mat_key: String, center: Vector3, r_top: float, r_bot: float, h: float, segs: int = 12) -> Dictionary:
	return {"mat": mat_key, "type": "cyl", "pos": center, "r_top": r_top, "r_bot": r_bot, "h": h, "segs": segs}


func _box_shape(size: Vector3, offset: Vector3) -> Array:
	var shape := BoxShape3D.new()
	shape.size = size
	return [shape, Transform3D(Basis.IDENTITY, offset)]


func _build_mesh_from_parts(parts: Array) -> ArrayMesh:
	var grouped: Dictionary = {}
	for part in parts:
		var mkey := str(part.get("mat", "default"))
		if not grouped.has(mkey):
			grouped[mkey] = []
		grouped[mkey].append(part)

	var mesh := ArrayMesh.new()
	for mkey in grouped.keys():
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for part in grouped[mkey]:
			var prim: PrimitiveMesh
			if str(part.get("type", "box")) == "cyl":
				var cyl := CylinderMesh.new()
				cyl.top_radius = float(part.get("r_top", part.get("r", 0.5)))
				cyl.bottom_radius = float(part.get("r_bot", part.get("r", 0.5)))
				cyl.height = float(part.get("h", 1.0))
				cyl.radial_segments = int(part.get("segs", 12))
				prim = cyl
			else:
				var box := BoxMesh.new()
				box.size = part["size"] if part["size"] is Vector3 else _vec3(part["size"], Vector3.ONE)
				prim = box
			var basis := Basis.IDENTITY
			if part.has("rot"):
				basis = Basis.from_euler(part["rot"])
			elif part.has("rot_deg"):
				var rd := _vec3(part["rot_deg"])
				basis = Basis.from_euler(Vector3(deg_to_rad(rd.x), deg_to_rad(rd.y), deg_to_rad(rd.z)))
			var pos: Vector3 = part["pos"] if part["pos"] is Vector3 else _vec3(part["pos"])
			st.append_from(prim, 0, Transform3D(basis, pos))
		st.generate_tangents()
		st.set_material(_get_mat(mkey))
		st.commit(mesh)
	return mesh


func _floor_base_parts(slab_mat: String, base_mat: String) -> Array:
	var p: Array = []
	p.append(_box(base_mat, Vector3(0.0, -0.16, 0.0), Vector3(2.0, 0.24, 2.0)))
	p.append(_box(slab_mat, Vector3(-0.48, -0.02, -0.48), Vector3(0.92, 0.04, 0.92)))
	p.append(_box(slab_mat, Vector3(0.48, -0.022, -0.48), Vector3(0.92, 0.036, 0.92)))
	p.append(_box(slab_mat, Vector3(-0.48, -0.022, 0.48), Vector3(0.92, 0.036, 0.92)))
	p.append(_box(slab_mat, Vector3(0.48, -0.02, 0.48), Vector3(0.92, 0.04, 0.92)))
	return p


func _build_tile_definitions(tile_specs: Array) -> Array:
	var defs: Array = []
	for idx in range(tile_specs.size()):
		var t: Dictionary = tile_specs[idx]
		var tile_name := str(t.get("name", "tile_%d" % idx))
		var tmpl := str(t.get("template", "floor"))
		var m: Dictionary = t.get("mats", {})
		var parts: Array = []
		var shapes: Array = []

		var m_slab := str(m.get("slab", "floor"))
		var m_base := str(m.get("base", "mortar"))
		var m_accent := str(m.get("accent", "accent"))
		var m_dark := str(m.get("dark", "floor_dark"))
		var m_wall := str(m.get("wall", "wall"))
		var m_trim := str(m.get("trim", "trim"))
		var m_wood := str(m.get("wood", "wood"))
		var m_metal := str(m.get("metal", "metal"))
		var m_glow := str(m.get("glow", "glow"))
		var m_rune := str(m.get("rune", "rune"))
		var m_liquid := str(m.get("liquid", "liquid"))

		match tmpl:
			"floor":
				parts = _floor_base_parts(m_slab, m_base)
				shapes = _box_shape(Vector3(2.0, 0.28, 2.0), Vector3(0.0, -0.14, 0.0))

			"floor_accent":
				parts = _floor_base_parts(m_slab, m_base)
				parts.append(_box(m_accent, Vector3(-0.35, 0.004, -0.02), Vector3(0.55, 0.025, 0.16)))
				parts.append(_box(m_accent, Vector3(0.42, 0.004, 0.36), Vector3(0.46, 0.025, 0.38)))
				parts.append(_box(m_accent, Vector3(-0.02, 0.004, 0.52), Vector3(0.18, 0.025, 0.48)))
				parts.append(_box(m_accent, Vector3(0.28, 0.004, -0.56), Vector3(0.32, 0.022, 0.26)))
				shapes = _box_shape(Vector3(2.0, 0.28, 2.0), Vector3(0.0, -0.14, 0.0))

			"floor_runner":
				parts.append(_box(m_base, Vector3(0.0, -0.16, 0.0), Vector3(2.0, 0.24, 2.0)))
				parts.append(_box(m_trim, Vector3(0.0, -0.022, -0.84), Vector3(1.94, 0.044, 0.24)))
				parts.append(_box(m_trim, Vector3(0.0, -0.022, 0.84), Vector3(1.94, 0.044, 0.24)))
				parts.append(_box(m_dark, Vector3(-0.46, -0.02, 0.0), Vector3(0.88, 0.042, 1.32)))
				parts.append(_box(m_dark, Vector3(0.46, -0.02, 0.0), Vector3(0.88, 0.042, 1.32)))
				shapes = _box_shape(Vector3(2.0, 0.28, 2.0), Vector3(0.0, -0.14, 0.0))

			"floor_grate":
				parts.append(_box(m_base, Vector3(0.0, -0.24, 0.0), Vector3(2.0, 0.12, 2.0)))
				parts.append(_box(m_trim, Vector3(0.0, -0.09, -0.82), Vector3(2.0, 0.18, 0.36)))
				parts.append(_box(m_trim, Vector3(0.0, -0.09, 0.82), Vector3(2.0, 0.18, 0.36)))
				parts.append(_box(m_trim, Vector3(-0.82, -0.09, 0.0), Vector3(0.36, 0.18, 1.28)))
				parts.append(_box(m_trim, Vector3(0.82, -0.09, 0.0), Vector3(0.36, 0.18, 1.28)))
				for i in range(-2, 3):
					parts.append(_box(m_metal, Vector3(i * 0.26, -0.03, 0.0), Vector3(0.07, 0.05, 1.32)))
				parts.append(_box(m_metal, Vector3(0.0, -0.045, -0.35), Vector3(1.32, 0.04, 0.07)))
				parts.append(_box(m_metal, Vector3(0.0, -0.045, 0.35), Vector3(1.32, 0.04, 0.07)))
				shapes = _box_shape(Vector3(2.0, 0.28, 2.0), Vector3(0.0, -0.14, 0.0))

			"floor_liquid":
				parts.append(_box(m_base, Vector3(0.0, -0.26, 0.0), Vector3(2.0, 0.12, 2.0)))
				parts.append(_box(m_liquid, Vector3(0.0, -0.15, 0.0), Vector3(2.0, 0.10, 2.0)))
				if bool(t.get("solid_collider", false)):
					shapes = _box_shape(Vector3(2.0, 0.28, 2.0), Vector3(0.0, -0.14, 0.0))

			"floor_bridge":
				parts.append(_box(m_wood, Vector3(0.0, -0.18, -0.72), Vector3(2.0, 0.18, 0.20)))
				parts.append(_box(m_wood, Vector3(0.0, -0.18, 0.72), Vector3(2.0, 0.18, 0.20)))
				parts.append(_box(m_wood, Vector3(0.0, -0.18, 0.0), Vector3(2.0, 0.16, 0.18)))
				for i in range(6):
					var px := -0.82 + i * 0.328
					parts.append(_box(m_wood, Vector3(px, -0.045, 0.0), Vector3(0.28, 0.09, 1.92)))
				parts.append(_box(m_metal, Vector3(0.0, 0.02, -0.88), Vector3(2.0, 0.06, 0.12)))
				parts.append(_box(m_metal, Vector3(0.0, 0.02, 0.88), Vector3(2.0, 0.06, 0.12)))
				shapes = _box_shape(Vector3(2.0, 0.26, 2.0), Vector3(0.0, -0.13, 0.0))

			"floor_altar":
				parts.append(_box(m_base, Vector3(0.0, -0.16, 0.0), Vector3(2.0, 0.24, 2.0)))
				parts.append(_box(m_dark, Vector3(0.0, -0.02, 0.0), Vector3(1.92, 0.04, 1.92)))
				parts.append(_box(m_trim, Vector3(0.0, 0.015, 0.0), Vector3(1.56, 0.03, 1.56)))
				parts.append(_box(m_dark, Vector3(0.0, 0.032, 0.0), Vector3(1.24, 0.02, 1.24)))
				parts.append(_box(m_rune, Vector3(0.0, 0.044, -0.48), Vector3(1.04, 0.016, 0.09)))
				parts.append(_box(m_rune, Vector3(0.0, 0.044, 0.48), Vector3(1.04, 0.016, 0.09)))
				parts.append(_box(m_rune, Vector3(-0.48, 0.044, 0.0), Vector3(0.09, 0.016, 0.88)))
				parts.append(_box(m_rune, Vector3(0.48, 0.044, 0.0), Vector3(0.09, 0.016, 0.88)))
				parts.append(_box(m_rune, Vector3(0.0, 0.046, 0.0), Vector3(0.36, 0.018, 0.36), Vector3(0.0, deg_to_rad(45.0), 0.0)))
				shapes = _box_shape(Vector3(2.0, 0.30, 2.0), Vector3(0.0, -0.11, 0.0))

			"wall_solid":
				var h := float(t.get("height", 2.2))
				var body_h := maxf(0.4, h - 0.50)
				parts.append(_box(m_base, Vector3(0.0, -0.14, 0.0), Vector3(2.0, 0.28, 2.0)))
				parts.append(_box(m_trim, Vector3(0.0, 0.15, 0.0), Vector3(2.04, 0.30, 2.04)))
				parts.append(_box(m_wall, Vector3(0.0, 0.30 + body_h * 0.5, 0.0), Vector3(1.94, body_h, 1.94)))
				parts.append(_box(m_wall, Vector3(-0.45, 0.30 + body_h * 0.25, 0.0), Vector3(0.98, body_h * 0.25, 2.00)))
				parts.append(_box(m_wall, Vector3(0.45, 0.30 + body_h * 0.62, 0.0), Vector3(0.98, body_h * 0.25, 2.00)))
				parts.append(_box(m_wall, Vector3(0.0, 0.30 + body_h * 0.44, 0.45), Vector3(2.00, body_h * 0.24, 0.98)))
				parts.append(_box(m_trim, Vector3(0.0, h - 0.10, 0.0), Vector3(2.06, 0.20, 2.06)))
				shapes = _box_shape(Vector3(2.0, h + 0.28, 2.0), Vector3(0.0, (h - 0.28) * 0.5, 0.0))

			"wall_low":
				var h := float(t.get("height", 0.85))
				var body_h := maxf(0.2, h - 0.40)
				parts.append(_box(m_base, Vector3(0.0, -0.14, 0.0), Vector3(2.0, 0.28, 2.0)))
				parts.append(_box(m_trim, Vector3(0.0, 0.12, 0.0), Vector3(2.02, 0.24, 2.02)))
				parts.append(_box(m_wall, Vector3(0.0, 0.24 + body_h * 0.5, 0.0), Vector3(1.92, body_h, 1.92)))
				parts.append(_box(m_trim, Vector3(0.0, h - 0.08, 0.0), Vector3(2.04, 0.16, 2.04)))
				shapes = _box_shape(Vector3(2.0, h + 0.28, 2.0), Vector3(0.0, (h - 0.28) * 0.5, 0.0))

			"wall_pillar":
				var h := float(t.get("height", 2.24))
				var shaft_h := maxf(0.4, h - 0.54)
				parts = _floor_base_parts(m_slab, m_base)
				parts.append(_box(m_trim, Vector3(0.0, 0.16, 0.0), Vector3(1.16, 0.32, 1.16)))
				parts.append(_box(m_wall, Vector3(0.0, 0.32 + shaft_h * 0.5, 0.0), Vector3(0.86, shaft_h, 0.86)))
				parts.append(_box(m_trim, Vector3(0.0, h - 0.11, 0.0), Vector3(1.18, 0.22, 1.18)))
				shapes = _box_shape(Vector3(2.0, 0.28, 2.0), Vector3(0.0, -0.14, 0.0))
				shapes.append_array(_box_shape(Vector3(1.1, h, 1.1), Vector3(0.0, h * 0.5, 0.0)))

			"wall_archway":
				parts = _floor_base_parts(m_dark, m_base)
				parts.append(_box(m_trim, Vector3(-0.82, 0.14, 0.0), Vector3(0.36, 0.28, 1.65)))
				parts.append(_box(m_trim, Vector3(0.82, 0.14, 0.0), Vector3(0.36, 0.28, 1.65)))
				parts.append(_box(m_wall, Vector3(-0.82, 1.04, 0.0), Vector3(0.32, 1.52, 1.50)))
				parts.append(_box(m_wall, Vector3(0.82, 1.04, 0.0), Vector3(0.32, 1.52, 1.50)))
				parts.append(_box(m_trim, Vector3(0.0, 1.96, 0.0), Vector3(2.04, 0.34, 1.72)))
				parts.append(_box(m_wall, Vector3(0.0, 2.16, 0.0), Vector3(2.00, 0.16, 1.88)))
				shapes = _box_shape(Vector3(2.0, 0.28, 2.0), Vector3(0.0, -0.14, 0.0))
				shapes.append_array(_box_shape(Vector3(0.36, 2.2, 1.65), Vector3(-0.82, 1.1, 0.0)))
				shapes.append_array(_box_shape(Vector3(0.36, 2.2, 1.65), Vector3(0.82, 1.1, 0.0)))

			"stairs":
				var rise := cell_size.y
				parts.append(_box(m_base, Vector3(0.0, -0.14, 0.0), Vector3(2.0, 0.28, 2.0)))
				for s in range(4):
					var step_h := rise * float(s + 1) / 4.0
					var z_pos := 0.75 - float(s) * 0.50
					if s == 0:
						parts.append(_box(m_trim, Vector3(0.0, step_h * 0.5, z_pos), Vector3(2.0, step_h, 0.50)))
					else:
						var body_h := step_h - 0.14
						parts.append(_box(m_wall, Vector3(0.0, body_h * 0.5, z_pos), Vector3(1.98, body_h, 0.50)))
						parts.append(_box(m_trim, Vector3(0.0, step_h - 0.07, z_pos), Vector3(2.0, 0.14, 0.50)))
					shapes.append_array(_box_shape(Vector3(2.0, step_h, 0.50), Vector3(0.0, step_h * 0.5, z_pos)))

			"prop_brazier":
				parts = _floor_base_parts(m_slab, m_base)
				parts.append(_box(m_trim, Vector3(0.0, 0.11, 0.0), Vector3(0.96, 0.22, 0.96)))
				parts.append(_cyl(m_metal, Vector3(0.0, 0.48, 0.0), 0.24, 0.34, 0.52, 8))
				parts.append(_cyl(m_metal, Vector3(0.0, 0.86, 0.0), 0.46, 0.26, 0.28, 8))
				parts.append(_cyl(m_glow, Vector3(0.0, 0.98, 0.0), 0.34, 0.40, 0.14, 8))
				parts.append(_box(m_glow, Vector3(-0.10, 1.07, 0.06), Vector3(0.20, 0.12, 0.18), Vector3(0.2, 0.5, 0.1)))
				parts.append(_box(m_glow, Vector3(0.11, 1.06, -0.07), Vector3(0.18, 0.14, 0.16), Vector3(-0.1, 0.8, -0.2)))
				shapes = _box_shape(Vector3(2.0, 0.28, 2.0), Vector3(0.0, -0.14, 0.0))
				shapes.append_array(_box_shape(Vector3(0.96, 1.10, 0.96), Vector3(0.0, 0.55, 0.0)))

			"prop_crate":
				parts = _floor_base_parts(m_slab, m_base)
				parts.append(_box(m_wood, Vector3(-0.32, 0.42, -0.22), Vector3(0.84, 0.84, 0.84)))
				parts.append(_box(m_metal, Vector3(-0.32, 0.42, -0.22), Vector3(0.88, 0.12, 0.88)))
				parts.append(_box(m_wood, Vector3(0.38, 0.32, 0.34), Vector3(0.64, 0.64, 0.64), Vector3(0.0, deg_to_rad(18.0), 0.0)))
				parts.append(_box(m_wood, Vector3(-0.24, 1.08, -0.18), Vector3(0.52, 0.48, 0.52), Vector3(0.0, deg_to_rad(-12.0), 0.0)))
				shapes = _box_shape(Vector3(2.0, 0.28, 2.0), Vector3(0.0, -0.14, 0.0))
				shapes.append_array(_box_shape(Vector3(1.5, 1.3, 1.4), Vector3(0.0, 0.65, 0.05)))

			"prop_foliage":
				parts = _floor_base_parts(m_slab, m_base)
				parts.append(_cyl(m_wood, Vector3(0.0, 0.60, 0.0), 0.18, 0.28, 1.20, 7))
				parts.append(_cyl(m_accent, Vector3(0.0, 1.48, 0.0), 0.35, 0.92, 0.85, 7))
				parts.append(_cyl(m_accent, Vector3(0.0, 2.08, 0.0), 0.10, 0.65, 0.68, 7))
				shapes = _box_shape(Vector3(2.0, 0.28, 2.0), Vector3(0.0, -0.14, 0.0))
				shapes.append_array(_box_shape(Vector3(0.65, 2.0, 0.65), Vector3(0.0, 1.0, 0.0)))

			"foundation":
				var top_y := maxf(0.2, cell_size.y - 0.28)
				var body_h := maxf(0.1, top_y - 0.14)
				parts.append(_box(m_trim, Vector3(0.0, 0.07, 0.0), Vector3(2.04, 0.14, 2.04)))
				parts.append(_box(m_wall, Vector3(0.0, 0.14 + body_h * 0.5, 0.0), Vector3(1.96, body_h, 1.96)))
				shapes = _box_shape(Vector3(2.0, top_y, 2.0), Vector3(0.0, top_y * 0.5, 0.0))

			"custom":
				if bool(t.get("include_floor", false)):
					parts = _floor_base_parts(m_slab, m_base)
					shapes = _box_shape(Vector3(2.0, 0.28, 2.0), Vector3(0.0, -0.14, 0.0))
				for p in t.get("parts", []):
					parts.append(p)
				for c in t.get("colliders", []):
					shapes.append_array(_box_shape(_vec3(c.get("size", [1, 1, 1])), _vec3(c.get("pos", [0, 0, 0]))))

			_:
				push_warning("Unknown template '%s' for tile '%s'; falling back to floor." % [tmpl, tile_name])
				parts = _floor_base_parts(m_slab, m_base)
				shapes = _box_shape(Vector3(2.0, 0.28, 2.0), Vector3(0.0, -0.14, 0.0))

		defs.append({
			"id": idx,
			"name": tile_name,
			"mesh": _build_mesh_from_parts(parts),
			"shapes": shapes
		})
	return defs


func _save_tile_source_scene(tile_defs: Array, theme: String) -> void:
	var root := Node3D.new()
	root.name = "%sTilesSource" % theme.to_pascal_case()

	var col := 0
	for def in tile_defs:
		var mi := MeshInstance3D.new()
		mi.name = def["name"]
		mi.mesh = def["mesh"]
		mi.position = Vector3((col % 5) * 3.0, 0.0, floor(col / 5.0) * 3.0)
		root.add_child(mi)
		mi.owner = root

		var shapes: Array = def["shapes"]
		if not shapes.is_empty():
			var sb := StaticBody3D.new()
			sb.name = "StaticBody3D"
			mi.add_child(sb)
			sb.owner = root
			for i in range(0, shapes.size(), 2):
				var cs := CollisionShape3D.new()
				cs.name = "CollisionShape3D_%d" % (i / 2)
				cs.shape = shapes[i]
				cs.transform = shapes[i + 1]
				sb.add_child(cs)
				cs.owner = root
		col += 1

	var packed := PackedScene.new()
	packed.pack(root)
	var path := "%s%s_tiles_source.tscn" % [mesh_lib_dir, theme]
	ResourceSaver.save(packed, path)
	root.free()
	print("Saved ", path)


func _save_mesh_library(tile_defs: Array, theme: String) -> MeshLibrary:
	var lib := MeshLibrary.new()
	for def in tile_defs:
		var id: int = def["id"]
		lib.create_item(id)
		lib.set_item_name(id, def["name"])
		lib.set_item_mesh(id, def["mesh"])
		if not (def["shapes"] as Array).is_empty():
			lib.set_item_shapes(id, def["shapes"])

	var path := "%s%s_mesh_library.tres" % [mesh_lib_dir, theme]
	ResourceSaver.save(lib, path)
	print("Saved ", path)
	return ResourceLoader.load(path) as MeshLibrary


func _save_environment_and_lighting(env_spec: Dictionary, theme: String) -> String:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = _color(env_spec.get("background_color", "#0e1018"))
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = _color(env_spec.get("ambient_color", "#3d4a6b"))
	env.ambient_light_energy = float(env_spec.get("ambient_energy", 0.72))
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = float(env_spec.get("exposure", 1.05))
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.4
	env.glow_enabled = true
	env.glow_intensity = float(env_spec.get("glow_intensity", 0.65))
	env.glow_bloom = 0.25
	env.glow_hdr_threshold = 1.15
	env.fog_enabled = bool(env_spec.get("fog_enabled", true))
	env.fog_light_color = _color(env_spec.get("fog_color", "#0f121c"))
	env.fog_density = float(env_spec.get("fog_density", 0.008))

	var env_path := "%s%s_environment.tres" % [env_dir, theme]
	ResourceSaver.save(env, env_path)
	var loaded_env := ResourceLoader.load(env_path) as Environment
	print("Saved ", env_path)

	var root := Node3D.new()
	root.name = "%sLighting" % theme.to_pascal_case()

	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = loaded_env
	root.add_child(we)
	we.owner = root

	var key_cfg: Dictionary = env_spec.get("key_light", {})
	var key := DirectionalLight3D.new()
	key.name = "KeyLight"
	key.light_color = _color(key_cfg.get("color", "#a8c2f5"))
	key.light_energy = float(key_cfg.get("energy", 0.95))
	key.shadow_enabled = true
	key.shadow_blur = 1.6
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	key.directional_shadow_max_distance = 80.0
	key.rotation_degrees = _vec3(key_cfg.get("rotation_deg", [-52.0, -35.0, 0.0]))
	root.add_child(key)
	key.owner = root

	var fill_cfg: Dictionary = env_spec.get("fill_light", {})
	var fill := DirectionalLight3D.new()
	fill.name = "RimFillLight"
	fill.light_color = _color(fill_cfg.get("color", "#735c52"))
	fill.light_energy = float(fill_cfg.get("energy", 0.25))
	fill.shadow_enabled = false
	fill.rotation_degrees = _vec3(fill_cfg.get("rotation_deg", [-28.0, 145.0, 0.0]))
	root.add_child(fill)
	fill.owner = root

	var packed := PackedScene.new()
	packed.pack(root)
	var lighting_path := "%s%s_lighting.tscn" % [env_dir, theme]
	ResourceSaver.save(packed, lighting_path)
	root.free()
	print("Saved ", lighting_path)
	return lighting_path


func _ensure_camera_rig(cam_spec: Dictionary) -> String:
	var path := cam_dir + "iso_camera_rig.tscn"
	if ResourceLoader.exists(path):
		return path

	var rig := Node3D.new()
	rig.name = "IsoCameraRig"
	var script_path := cam_dir + "iso_camera_rig.gd"
	if ResourceLoader.exists(script_path):
		rig.set_script(ResourceLoader.load(script_path))

	var yaw_pivot := Node3D.new()
	yaw_pivot.name = "YawPivot"
	yaw_pivot.rotation_degrees = Vector3(0.0, float(cam_spec.get("yaw_deg", 45.0)), 0.0)
	rig.add_child(yaw_pivot)
	yaw_pivot.owner = rig

	var pitch_pivot := Node3D.new()
	pitch_pivot.name = "PitchPivot"
	pitch_pivot.rotation_degrees = Vector3(float(cam_spec.get("pitch_deg", -35.264)), 0.0, 0.0)
	yaw_pivot.add_child(pitch_pivot)
	pitch_pivot.owner = rig

	var cam := Camera3D.new()
	cam.name = "Camera3D"
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = float(cam_spec.get("size", 24.0))
	cam.near = 0.1
	cam.far = 160.0
	cam.position = Vector3(0.0, 0.0, 45.0)
	cam.current = true
	pitch_pivot.add_child(cam)
	cam.owner = rig

	var packed := PackedScene.new()
	packed.pack(rig)
	ResourceSaver.save(packed, path)
	rig.free()
	print("Saved ", path)
	return path


func _ensure_brazier_light_prop() -> String:
	var path := prop_dir + "brazier_light.tscn"
	if ResourceLoader.exists(path):
		return path

	var light := OmniLight3D.new()
	light.name = "BrazierLight"
	var script_path := prop_dir + "brazier_light.gd"
	if ResourceLoader.exists(script_path):
		light.set_script(ResourceLoader.load(script_path))
	light.light_color = Color(1.0, 0.56, 0.20)
	light.light_energy = 2.6
	light.omni_range = 10.5
	light.omni_attenuation = 1.4
	light.shadow_enabled = true
	light.shadow_bias = 0.08

	var packed := PackedScene.new()
	packed.pack(light)
	ResourceSaver.save(packed, path)
	light.free()
	print("Saved ", path)
	return path


func _save_level_scene(
	spec: Dictionary,
	map_name: String,
	mesh_lib: MeshLibrary,
	lighting_path: String,
	cam_path: String,
	brazier_light_path: String
) -> String:
	var root := Node3D.new()
	root.name = map_name.to_pascal_case()

	var lighting := (ResourceLoader.load(lighting_path) as PackedScene).instantiate()
	lighting.name = "LevelLighting"
	root.add_child(lighting)
	lighting.owner = root

	var cam_spec: Dictionary = spec.get("camera", {})
	var cam_rig := (ResourceLoader.load(cam_path) as PackedScene).instantiate()
	cam_rig.name = "IsoCameraRig"
	cam_rig.position = _vec3(cam_spec.get("center", [0.0, 0.0, 0.0]))
	if cam_spec.has("size"):
		var cam_node := cam_rig.get_node_or_null("YawPivot/PitchPivot/Camera3D") as Camera3D
		if cam_node:
			cam_node.size = float(cam_spec["size"])
	root.add_child(cam_rig)
	cam_rig.owner = root

	var gm := GridMap.new()
	gm.name = "LevelGridMap"
	gm.mesh_library = mesh_lib
	gm.cell_size = cell_size
	gm.cell_center_x = true
	gm.cell_center_y = false
	gm.cell_center_z = true
	root.add_child(gm)
	gm.owner = root

	# Build tile name -> item id lookup
	var name_to_id: Dictionary = {}
	for id in mesh_lib.get_item_list():
		name_to_id[mesh_lib.get_item_name(id)] = id

	var rot_map := {
		0: gm.get_orthogonal_index_from_basis(Basis.IDENTITY),
		90: gm.get_orthogonal_index_from_basis(Basis(Vector3.UP, deg_to_rad(90.0))),
		180: gm.get_orthogonal_index_from_basis(Basis(Vector3.UP, deg_to_rad(180.0))),
		270: gm.get_orthogonal_index_from_basis(Basis(Vector3.UP, deg_to_rad(270.0))),
	}
	var rot_list := [rot_map[0], rot_map[90], rot_map[180], rot_map[270]]

	var legend: Dictionary = spec.get("legend", {})
	var layers: Array = spec.get("layers", [])

	# Compute centering offset from layer 0 dimensions
	var max_w := 0
	var max_h := 0
	for layer in layers:
		var rows: Array = layer.get("rows", [])
		max_h = maxi(max_h, rows.size())
		for r in rows:
			max_w = maxi(max_w, str(r).length())
	var ox := -int(floor(max_w / 2.0))
	var oz := -int(floor(max_h / 2.0))

	var lights_to_spawn: Array = []
	var placed_cells := 0

	for layer in layers:
		var y_lvl := int(layer.get("y", 0))
		var rows: Array = layer.get("rows", [])
		for z in range(rows.size()):
			var row_str := str(rows[z])
			for x in range(row_str.length()):
				var ch := row_str[x]
				if ch == " ":
					continue
				if not legend.has(ch):
					push_warning("Unmapped legend symbol '%s' at (%d, %d, %d)" % [ch, x, y_lvl, z])
					continue
				var entry: Dictionary = legend[ch]
				var tile_name := str(entry.get("tile", ""))
				if not name_to_id.has(tile_name):
					push_warning("Unknown tile '%s' for symbol '%s'" % [tile_name, ch])
					continue
				var item_id: int = name_to_id[tile_name]
				var orient: int = rot_map[0]
				if bool(entry.get("random_rot", false)):
					orient = rot_list[(x * 7 + z * 13 + y_lvl * 5) % 4]
				else:
					var deg := int(entry.get("rot_deg", 0)) % 360
					if deg < 0:
						deg += 360
					orient = rot_map.get(deg, rot_map[0])

				var cell := Vector3i(x + ox, y_lvl, z + oz)
				gm.set_cell_item(cell, item_id, orient)
				placed_cells += 1

				if entry.has("light"):
					var lcfg: Dictionary = entry["light"]
					var offset := _vec3(lcfg.get("offset", [0.0, 1.55, 0.0]))
					lights_to_spawn.append({
						"pos": gm.map_to_local(cell) + offset,
						"cfg": lcfg
					})

	# Spawn point lights
	var lights_root := Node3D.new()
	lights_root.name = "PointLights"
	root.add_child(lights_root)
	lights_root.owner = root

	var brazier_scene := ResourceLoader.load(brazier_light_path) as PackedScene
	for i in range(lights_to_spawn.size()):
		var info: Dictionary = lights_to_spawn[i]
		var lcfg: Dictionary = info["cfg"]
		var node: OmniLight3D
		if bool(lcfg.get("flicker", true)):
			node = brazier_scene.instantiate() as OmniLight3D
		else:
			node = OmniLight3D.new()
			node.shadow_enabled = true
			node.shadow_bias = 0.08
		node.name = "PointLight_%02d" % (i + 1)
		node.position = info["pos"]
		node.light_color = _color(lcfg.get("color", "#ff8f33"))
		var energy := float(lcfg.get("energy", 2.6))
		node.light_energy = energy
		if node.get_script() != null and "base_energy" in node:
			node.set("base_energy", energy)
		node.omni_range = float(lcfg.get("range", 10.5))
		node.omni_attenuation = float(lcfg.get("attenuation", 1.4))
		node.shadow_enabled = bool(lcfg.get("shadow", true))
		lights_root.add_child(node)
		node.owner = root

	# Spawn marker
	var spawn := Marker3D.new()
	spawn.name = "PlayerSpawn"
	if spec.has("player_spawn_cell"):
		var sc := _vec3(spec["player_spawn_cell"])
		var spawn_cell := Vector3i(int(sc.x) + ox, int(sc.y), int(sc.z) + oz)
		spawn.position = gm.map_to_local(spawn_cell) + Vector3(0.0, 0.05, 0.0)
	else:
		spawn.position = Vector3(0.0, 0.05, 0.0)
	root.add_child(spawn)
	spawn.owner = root

	var packed := PackedScene.new()
	packed.pack(root)
	var level_path := "%s%s.tscn" % [level_dir, map_name]
	var err := ResourceSaver.save(packed, level_path)
	root.free()
	if err != OK:
		push_error("Failed saving %s: %d" % [level_path, err])
	else:
		print("Saved %s (%d cells, %d lights)" % [level_path, placed_cells, lights_to_spawn.size()])
	return level_path
