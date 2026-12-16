extends SceneTree

## Verification & 3D showcase capture for the League-of-Legends stylized VFX update:
##   01_frozen_and_lol_aura.png    — Image 1 Frozen coating + Image 3 crisp scalable LoL Burn Aura
##   02_shadow_vfx.png             — Image 2 Shadow character coating + polar swirling ground vortex
##   03_poison_spread_tendril.png  — Image 4 Flowing lime-green Poison spread tendril + flecks
##   04_poison_slash_arc.png       — Image 5 Reusable multi-color LoL Slash (Poison green)

var _failures: Array[String] = []
var _capture_dir: String = ""


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			_capture_dir = arg.substr("--capture=".length())
	call_deferred(&"_run")


func _run() -> void:
	await _run_showcase()

	if _failures.is_empty():
		print("PASS: All LoL-style 3D VFX showcase tests succeeded!")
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


func _run_showcase() -> void:
	var dungeon_scene := load("res://world/levels/sample_dungeon.tscn") as PackedScene
	var zombie_scene := load("res://entities/enemies/zombie/zombie.tscn") as PackedScene
	_assert(dungeon_scene != null and zombie_scene != null, "Required scenes must load")
	if dungeon_scene == null or zombie_scene == null:
		return

	var level := dungeon_scene.instantiate() as LevelSpawner
	root.add_child(level)
	await process_frame
	await process_frame
	await process_frame

	var player := level.player
	if level.hud:
		level.hud.visible = false
	player.facing_dir = Vector3.BACK
	player.model_pivot.rotation.y = 0.0

	# Spawn 2 zombies framed clearly near the player.
	var z_left := zombie_scene.instantiate() as Zombie3D
	var z_right := zombie_scene.instantiate() as Zombie3D
	for z in [z_left, z_right]:
		level.add_child(z)
		z.health.max_health = 800.0
		z.health.reset()
		z.stagger(8.0)
	z_left.global_position = player.global_position + Vector3(-1.5, 0.0, 1.9)
	z_right.global_position = player.global_position + Vector3(1.8, 0.0, 2.0)
	await process_frame

	# 1. Image 1 (Frozen body coating on z_left, partial Chill on z_right) + Image 3 (LoL Burn Aura).
	player.cards.add_card(load("res://data/cards/normal/hot_take.tres") as CardData)
	z_left.status.apply_chill(100.0)
	z_right.status.apply_chill(60.0)
	for i in 16:
		await physics_frame
	_assert(z_left.status.is_frozen(), "z_left must be frozen")
	await _capture("01_frozen_and_lol_aura.png")

	# Clear chill & hide burn aura temporarily so Images 2, 4, 5 read cleanly on their own.
	z_left.status.consume_freeze()
	z_right.status.chill = 0.0
	var aura := player.passives.get_node_or_null(^"Passive_burn_aura") as Node3D
	if aura:
		aura.visible = false

	# 2. Image 2 (Shadow character coating + swirling purple ground vortex on z_left).
	var shadow_fx := ShadowVfx3D.attach(z_left, 2.3, 0.0)
	_assert(shadow_fx != null, "ShadowVfx3D must attach cleanly")
	for i in 18:
		await physics_frame
	await _capture("02_shadow_vfx.png")
	shadow_fx.stop()

	# 3. Image 4 (Flowing lime-green Poison spread tendril slithering from z_left to z_right).
	var tendril := DotSpreadTendril3D.spawn(level, z_left.global_position + Vector3(0.0, 1.0, 0.0), z_right, DotSpreadTendril3D.Style.POISON, 0.42)
	_assert(tendril != null, "DotSpreadTendril3D must spawn cleanly")
	for i in 12:
		await physics_frame
	await _capture("03_poison_spread_tendril.png")

	# Wait for tendril & shadow fadeout cleanup (~0.92s total).
	for i in 52:
		await physics_frame
	_assert(not is_instance_valid(tendril), "DotSpreadTendril3D must self-free cleanly")

	# 4. Image 5 (Upgraded LoL multi-color Slash using SlashData.gradient_poison()).
	var poison_slash := SlashData.new()
	poison_slash.rotation_degrees = Vector3(0.0, 0.0, 16.0)
	poison_slash.arc_center = Vector3(0.0, 1.12, 0.15)
	poison_slash.arc_start_angle = 145.0
	poison_slash.arc_end_angle = -60.0
	poison_slash.arc_inner_radius = 0.48
	poison_slash.arc_outer_radius = 1.65
	poison_slash.sweep_frames = 8
	poison_slash.hold_frames = 6
	poison_slash.erode_frames = 14
	poison_slash.tail_length = 0.85
	poison_slash.gradient = SlashData.gradient_poison()
	var s_fx := SlashEffect.spawn(player.model_pivot, poison_slash, player.time)
	_assert(s_fx != null, "Poison SlashEffect must spawn cleanly")
	for i in 8:
		await physics_frame
	await _capture("04_poison_slash_arc.png")

	level.queue_free()
	await process_frame
