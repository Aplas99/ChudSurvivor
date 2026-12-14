extends SceneTree

## Verification & optional 3D screenshot capture for XpPickup3D (Sprite Fusion pickup VFX).
## Headless check:
##   Godot_v4.8-stable_win64_console.exe --headless --path . --script res://test/test_xp_pickup.gd
## Visual render capture:
##   Godot_v4.8-stable_win64_console.exe --resolution 1280x720 --path . --script res://test/test_xp_pickup.gd -- --capture=<dir>

var _failures: Array[String] = []
var _capture_dir: String = ""


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			_capture_dir = arg.substr("--capture=".length())
	call_deferred(&"_run")


func _run() -> void:
	await _test_xp_pickup_lifecycle()

	if _failures.is_empty():
		print("PASS: XP pickup 3D VFX verification succeeded!")
		quit(0)
	else:
		for msg in _failures:
			push_error("FAIL: " + msg)
		quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)


func _capture(filename: String) -> void:
	if _capture_dir.is_empty():
		return
	await process_frame
	await process_frame
	var img := root.get_viewport().get_texture().get_image()
	if img:
		var out_path := _capture_dir.path_join(filename)
		if img.save_png(out_path) == OK:
			print("CAPTURED: ", out_path)


func _test_xp_pickup_lifecycle() -> void:
	var dungeon_scene := load("res://world/levels/sample_dungeon.tscn") as PackedScene
	_assert(dungeon_scene != null, "sample_dungeon.tscn must load")
	if dungeon_scene == null:
		return

	var level := dungeon_scene.instantiate() as LevelSpawner
	root.add_child(level)
	await process_frame
	await process_frame
	await process_frame

	var player := level.player
	_assert(player != null, "Player must spawn")
	if player == null:
		return

	if level.hud:
		level.hud.visible = false

	# Instantiate a deterministic Zombie3D right in front of the player to kill cleanly.
	var zombie_scene := load("res://entities/enemies/zombie/zombie.tscn") as PackedScene
	_assert(zombie_scene != null, "zombie.tscn must load")
	if zombie_scene == null:
		level.queue_free()
		return
	var target_zombie := zombie_scene.instantiate() as Zombie3D
	level.add_child(target_zombie)
	target_zombie.global_position = player.global_position + Vector3(0.4, 0.0, 2.2)
	target_zombie.stagger(5.0)
	await process_frame

	var xp_before := player.experience.current_xp
	var expected_xp := target_zombie.xp_reward

	# Kill the zombie -> should spawn XpPickup3D drop burst instead of instant XP.
	target_zombie.health.take_damage(9999.0)
	await process_frame

	var drops := get_nodes_in_group(&"xp_pickups")
	_assert(drops.size() >= 2, "Killing zombie should spawn multiple XpPickup3D crystals (got %d)" % drops.size())
	_assert(absf(player.experience.current_xp - xp_before) < 0.01, "XP should be awarded when gems are collected, not before")

	# Hold magnet briefly so we can capture idle hovering/orbiting/glinting crystals on the dungeon floor!
	for d in drops:
		var gem := d as XpPickup3D
		if gem:
			gem.min_idle_before_magnet = 0.65

	# Wait for drop hop + bounce to settle into IDLE (~0.55s = 33 frames).
	for i in 35:
		await physics_frame
	await _capture("01_idle_gems_orbit_glint.png")

	# Trigger magnet flight and capture curved Bezier ribbon flight!
	for d in get_nodes_in_group(&"xp_pickups"):
		var gem := d as XpPickup3D
		if gem:
			gem.collect()

	# Wait ~0.30s (18 frames: 0.10s LIFT + 0.20s into 0.34s FLY) for mid-flight arc + trail.
	for i in 18:
		await physics_frame
	await _capture("02_magnet_bezier_flight.png")

	# Wait ~0.18s (11 frames) for arrival POP, squash/stretch flash, expanding shockwave ring, and radial star burst!
	for i in 11:
		await physics_frame
	await _capture("03_pop_ring_and_sparks.png")

	# Wait ~0.26s (16 frames) for boomerang homing sparks absorbing into player + rising twinkling motes!
	for i in 16:
		await physics_frame
	await _capture("04_homing_absorb_motes.png")

	# Verify exact XP was granted.
	var gained := player.experience.current_xp - xp_before
	_assert(absf(gained - expected_xp) < 0.1, "Player should gain exact zombie xp_reward (expected %.1f, got %.1f)" % [expected_xp, gained])

	# Wait for all rings, homing sparks, and rising motes to finish and self-free cleanly (~1.4s).
	for i in 90:
		await physics_frame
	_assert(get_nodes_in_group(&"xp_pickups").is_empty(), "All XpPickup3D nodes must self-free cleanly after absorption")

	level.queue_free()
	await process_frame
