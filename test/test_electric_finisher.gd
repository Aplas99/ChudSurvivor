extends SceneTree

## Verification & optional screenshot capture script for the 3D Electric Finisher VFX.
## Headless check:
##   Godot_v4.8-stable_win64_console.exe --headless --path . --script res://test/test_electric_finisher.gd
## Visual frame capture (saves PNGs to -- --capture=<dir>):
##   Godot_v4.8-stable_win64_console.exe --path . --script res://test/test_electric_finisher.gd -- --capture=<dir>

var _failures: Array[String] = []
var _capture_dir: String = ""


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			_capture_dir = arg.substr("--capture=".length())
	call_deferred(&"_run")


func _run() -> void:
	await _test_electric_finisher_flow()

	if _failures.is_empty():
		print("PASS: Electric finisher 3D VFX verification succeeded!")
		quit(0)
	else:
		for msg in _failures:
			push_error("FAIL: " + msg)
		quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)


func _count_by_script(node: Node, target_script: Script) -> int:
	var n := 0
	if node.get_script() == target_script:
		n += 1
	for child in node.get_children():
		n += _count_by_script(child, target_script)
	return n


func _capture(filename: String) -> void:
	if _capture_dir.is_empty():
		return
	await process_frame
	await process_frame
	var img := root.get_viewport().get_texture().get_image()
	if img:
		var out_path := _capture_dir.path_join(filename)
		var err := img.save_png(out_path)
		if err == OK:
			print("CAPTURED: ", out_path)
		else:
			push_warning("Failed to save capture: " + out_path)


func _test_electric_finisher_flow() -> void:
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
	_assert(player != null, "LevelSpawner should spawn player")
	if player == null:
		return

	# Ensure Attack_3 has ElectricFinisherVfxData and weighty gravitas pacing configured.
	_assert(player.weapon != null and player.weapon.combo_attacks.size() >= 3, "Sword must have 3 combo attacks")
	var atk3 := player.weapon.combo_attacks[2]
	_assert(atk3.vfx is ElectricFinisherVfxData, "Attack_3 should have ElectricFinisherVfxData")
	_assert(atk3.slash != null and atk3.slash.gradient != null, "Slash_3 should have electric gradient")
	_assert(atk3.use_weighty_pacing and atk3.get_total_frames() >= 90, "Attack_3 should have weighty pacing and ~0.5s longer total duration")
	var apex_pace := atk3.get_animation_pace_multiplier(float(atk3.startup_frames) * 0.6)
	var snap_pace := atk3.get_animation_pace_multiplier(float(atk3.startup_frames) * 0.9)
	_assert(apex_pace < 0.5 and snap_pace > 1.8, "Attack_3 should slow at apex hang (%.2f) and snap fast into contact (%.2f)" % [apex_pace, snap_pace])
	_assert(atk3.get_lunge_multiplier(10.0) < 0.5 and atk3.get_lunge_multiplier(float(atk3.startup_frames)) > 1.5,
		"Attack_3 should brace feet during windup and surge on downswing")

	# Face player along +Z and spawn two deterministic zombies in front so the finisher hits one and chains visually to the other.
	player.facing_dir = Vector3.BACK
	player.model_pivot.rotation.y = 0.0
	if level.hud:
		level.hud.visible = false
	var zombie_scene := load("res://entities/enemies/zombie/zombie.tscn") as PackedScene
	if zombie_scene:
		var z0 := zombie_scene.instantiate() as Zombie3D
		var z1 := zombie_scene.instantiate() as Zombie3D
		level.add_child(z0)
		level.add_child(z1)
		z0.global_position = player.global_position + Vector3(0.0, 0.0, 1.55)
		z1.global_position = player.global_position + Vector3(2.4, 0.0, 2.35)
		z0.stagger(4.0)
		z1.stagger(4.0)
		await process_frame

	# 1. Start combo hit 1 -> verify NO electric VFX spawns.
	player.trigger_attack()
	for i in 6:
		await physics_frame
	_assert(_count_by_script(root, ElectricCharge3D) == 0, "Attack_1 must not spawn ElectricCharge3D")
	_assert(_count_by_script(root, ElectricStrike3D) == 0, "Attack_1 must not spawn ElectricStrike3D")

	# 2. Chain into combo hit 2 -> verify NO electric VFX spawns.
	player.trigger_attack()
	for i in 18:
		await physics_frame
	_assert(_count_by_script(root, ElectricCharge3D) == 0, "Attack_2 must not spawn ElectricCharge3D")
	_assert(_count_by_script(root, ElectricStrike3D) == 0, "Attack_2 must not spawn ElectricStrike3D")

	# 3. Chain into combo hit 3 (Finisher!) -> wait until Attack_3 begins.
	player.trigger_attack()
	var charge_seen := false
	for i in 28:
		await physics_frame
		if _count_by_script(root, ElectricCharge3D) > 0:
			charge_seen = true
			break
	_assert(charge_seen, "Attack_3 windup must spawn ElectricCharge3D")

	# Advance into late windup (apex hang around frame 34) to capture blade crackle + stepped sky leader bolt!
	for i in 33:
		await physics_frame
	await _capture("01_windup_charge_leader.png")

	# Advance to trigger frame (frame 45+) and verify ElectricStrike3D + ElectricImpact3D spawn!
	var strike_seen := false
	var impact_seen := false
	for i in 26:
		await physics_frame
		if _count_by_script(root, ElectricStrike3D) > 0:
			strike_seen = true
		if _count_by_script(root, ElectricImpact3D) > 0:
			impact_seen = true
		if strike_seen and impact_seen:
			break
	_assert(strike_seen, "Attack_3 active frame must spawn ElectricStrike3D")
	_assert(impact_seen, "Attack_3 hitting an enemy must spawn ElectricImpact3D")
	for i in 3:
		await physics_frame
	await _capture("02_strike_and_impact.png")

	# Advance ~14 physics frames (~0.23s) for secondary restrike, bouncing sparks, ring, and scorch.
	for i in 14:
		await physics_frame
	await _capture("03_restrike_and_sparks.png")

	# Advance ~24 more frames (~0.40s) for afterglow + scorch + smoke.
	for i in 24:
		await physics_frame
	await _capture("04_afterglow_and_scorch.png")

	# Verify clean self-cleanup after full VFX lifetime (~2.6s).
	for i in 170:
		await physics_frame
	_assert(_count_by_script(root, ElectricCharge3D) == 0, "ElectricCharge3D must clean up after finish")
	_assert(_count_by_script(root, ElectricStrike3D) == 0, "ElectricStrike3D must clean up after finish")
	_assert(_count_by_script(root, ElectricImpact3D) == 0, "ElectricImpact3D must clean up after finish")

	level.queue_free()
	await process_frame
