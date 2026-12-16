extends SceneTree

## Verification & 3D render showcase for all Phase 1A/1B/2 VFX animations:
## - Frost Orbit (ice shader + ribbon trails) & Burn Aura (swirling fire ring + flames + embers)
## - Enemy Statuses (Frozen ice prison, Burning flames, Shocked crackle)
## - Elemental Reactions (SHATTER ice burst + lances, PLASMA magenta detonation + chain arcs)
## - Always-On Dodge afterimages, Bullet Time screen warp, and Parry Shock Pulse

var _failures: Array[String] = []
var _capture_dir: String = ""


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			_capture_dir = arg.substr("--capture=".length())
	call_deferred(&"_run")


func _run() -> void:
	await _test_all_phase2_vfx()

	if _failures.is_empty():
		print("PASS: All Phase 2 3D VFX animations verified!")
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
		if img.save_png(out_path) == OK:
			print("CAPTURED: ", out_path)


func _test_all_phase2_vfx() -> void:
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

	# Equip Frost Orbit + Burn Aura + Multitasking (3 orbiting ice crystals!).
	player.cards.add_card(load("res://data/cards/normal/personal_space.tres") as CardData)
	player.cards.add_card(load("res://data/cards/normal/hot_take.tres") as CardData)
	player.cards.add_card(load("res://data/cards/normal/multitasking.tres") as CardData)
	player.cards.add_card(load("res://data/cards/advanced/parry_pilled.tres") as CardData)

	# Spawn 3 test zombies showcasing Frozen, Burning, and Shocked status VFX!
	var z_frozen := zombie_scene.instantiate() as Zombie3D
	var z_burn := zombie_scene.instantiate() as Zombie3D
	var z_shock := zombie_scene.instantiate() as Zombie3D
	for z in [z_frozen, z_burn, z_shock]:
		level.add_child(z)
		z.health.max_health = 500.0
		z.health.reset()
		z.stagger(6.0)
	z_frozen.global_position = player.global_position + Vector3(-1.8, 0.0, 2.2)
	z_burn.global_position = player.global_position + Vector3(1.8, 0.0, 2.1)
	z_shock.global_position = player.global_position + Vector3(0.0, 0.0, 3.2)
	await process_frame

	z_frozen.status.apply_chill(100.0)
	z_burn.status.apply_burn(3, 4.0, 6.0, player)
	z_shock.status.apply_shock(2, 6.0)

	# Let passives orbit & burn flames flicker for 18 frames (~0.3s) then capture Frame 1!
	for i in 18:
		await physics_frame
	_assert(_count_by_script(root, StatusVfx3D) >= 3, "Frozen, Burning, and Shocked zombies must spawn StatusVfx3D")
	await _capture("01_passives_and_statuses.png")

	# Frame 2: Detonate SHATTER on z_frozen!
	var shatter_ctx := HitContext.create(player, &"sword_combo", &"melee", &"physical", 0)
	shatter_ctx.is_heavy_finisher = true
	var r1 := ReactionResolver.resolve_hit(player, z_frozen, 30.0, shatter_ctx)
	_assert(r1.has(&"shatter"), "SHATTER reaction must trigger")
	_assert(_count_by_script(root, ShatterBurst3D) >= 1, "SHATTER must spawn ShatterBurst3D")
	for i in 5:
		await physics_frame
	await _capture("02_shatter_reaction.png")

	# Frame 3: Detonate PLASMA on z_burn (chains to z_shock & z_frozen)!
	var plasma_ctx := HitContext.create(player, &"sword_combo", &"melee", &"lightning", 0)
	plasma_ctx.status_element = &"lightning"
	plasma_ctx.status_amount = 50.0
	var r2 := ReactionResolver.resolve_hit(player, z_burn, 30.0, plasma_ctx)
	_assert(r2.has(&"plasma"), "PLASMA reaction must trigger")
	_assert(_count_by_script(root, PlasmaBlast3D) >= 1, "PLASMA must spawn PlasmaBlast3D")
	for i in 5:
		await physics_frame
	await _capture("03_plasma_reaction.png")

	# Frame 4: Dodge afterimage + Bullet Time screen overlay + Parry Shock Pulse!
	player.start_dodge()
	var feedback := HitFeedbackService.get_service(player)
	feedback.start_bullet_time(1.2, 0.25, 0.92)
	CardTriggerDispatcher.on_parry(player, player.cards, z_shock.attack_hitbox)
	_assert(_count_by_script(root, DodgeVfx3D) >= 1, "Dodge must spawn DodgeVfx3D")
	_assert(_count_by_script(root, ParryShockWave3D) >= 1, "Parry Shock Pulse must spawn ParryShockWave3D")
	_assert(_count_by_script(root, BulletTimeOverlay) >= 1, "Bullet Time must spawn BulletTimeOverlay")
	for i in 7:
		await physics_frame
	await _capture("04_dodge_bullettime_parry.png")

	feedback.stop_bullet_time()

	# Wait for transient one-shot reaction/dodge/parry VFX to self-free cleanly.
	for i in 65:
		await physics_frame
	_assert(_count_by_script(root, ShatterBurst3D) == 0, "ShatterBurst3D must clean up")
	_assert(_count_by_script(root, PlasmaBlast3D) == 0, "PlasmaBlast3D must clean up")
	_assert(_count_by_script(root, DodgeVfx3D) == 0, "DodgeVfx3D must clean up")
	_assert(_count_by_script(root, ParryShockWave3D) == 0, "ParryShockWave3D must clean up")

	level.queue_free()
	await process_frame
