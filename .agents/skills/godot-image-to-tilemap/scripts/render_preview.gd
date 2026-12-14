extends SceneTree
## Loads a generated Godot 3D level scene and captures gameplay + overview PNG screenshots
## so the agent can visually compare the rendered GridMap against the source reference image.
##
## Usage:
##   godot --path <project_dir> --windowed --resolution 1280x720 --script <this_script> -- --scene res://world/levels/my_map.tscn --out <dir>

var _frames := 0
var _stage := 0
var _level: Node3D = null
var _out_dir := ""
var _overview_size := 42.0


func _init() -> void:
	var scene_path := _parse_arg("--scene")
	_out_dir = _parse_arg("--out")
	var ov_str := _parse_arg("--overview-size")
	if not ov_str.is_empty():
		_overview_size = float(ov_str)

	if scene_path.is_empty() or _out_dir.is_empty():
		push_error("Usage: -- --scene <res://...tscn> --out <output_dir>")
		quit(1)
		return

	if not _out_dir.ends_with("/") and not _out_dir.ends_with("\\"):
		_out_dir += "/"
	DirAccess.make_dir_recursive_absolute(_out_dir)

	var packed := ResourceLoader.load(scene_path) as PackedScene
	if packed == null:
		push_error("Failed to load scene: %s" % scene_path)
		quit(1)
		return

	_level = packed.instantiate() as Node3D
	root.add_child(_level)
	var gm := _find_gridmap(_level)
	if gm:
		print("Loaded %s (%d GridMap cells)" % [scene_path, gm.get_used_cells().size()])


func _parse_arg(flag: String) -> String:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == flag and i + 1 < args.size():
			return args[i + 1]
		if args[i].begins_with(flag + "="):
			return args[i].substr(flag.length() + 1)
	return ""


func _find_gridmap(node: Node) -> GridMap:
	if node is GridMap:
		return node as GridMap
	for child in node.get_children():
		var found := _find_gridmap(child)
		if found:
			return found
	return null


func _find_camera(node: Node) -> Camera3D:
	if node is Camera3D:
		return node as Camera3D
	for child in node.get_children():
		var found := _find_camera(child)
		if found:
			return found
	return null


func _process(_delta: float) -> bool:
	_frames += 1
	if _stage == 0 and _frames == 12:
		var img := root.get_texture().get_image()
		var gp_path := _out_dir + "preview_gameplay.png"
		img.save_png(gp_path)
		print("Captured ", gp_path)

		var cam := _find_camera(_level)
		var rig := _level.get_node_or_null("IsoCameraRig")
		if rig and "_target_zoom" in rig:
			rig.set("_target_zoom", _overview_size)
		if cam:
			cam.size = _overview_size
		_stage = 1
	elif _stage == 1 and _frames == 22:
		var img := root.get_texture().get_image()
		var ov_path := _out_dir + "preview_overview.png"
		img.save_png(ov_path)
		print("Captured ", ov_path)
		quit(0)
	return false
