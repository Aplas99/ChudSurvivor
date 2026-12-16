extends SceneTree

## Headless verification script for the Chud Survivor Sound Effect System.
## Run with:
##   Godot_v4.8-stable_win64_console.exe --headless --path . --script res://test/test_sfx_system.gd

var _failures: Array[String] = []
var _played_cues: Array[StringName] = []


func _init() -> void:
	call_deferred(&"_run_tests")


func _run_tests() -> void:
	_test_audio_bus_layout()
	_test_library_and_cues()
	await _test_manager_pooling_and_dsp()
	await _test_live_gameplay_and_ui_hooks()

	if _failures.is_empty():
		print("PASS: All SFX system tests succeeded! (%d cue events verified)" % _played_cues.size())
		quit(0)
	else:
		for msg in _failures:
			push_error("FAIL: " + msg)
		quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)


func _assert_approx(a: float, b: float, eps: float, msg: String) -> void:
	if absf(a - b) > eps:
		_failures.append("%s (expected %.4f, got %.4f)" % [msg, b, a])


func _test_audio_bus_layout() -> void:
	for bus_name in ["Master", "SFX", "UI", "Ambience", "Music"]:
		var idx := AudioServer.get_bus_index(StringName(bus_name))
		_assert(idx >= 0, "Audio bus '%s' must exist in default_bus_layout.tres" % bus_name)

	var master_idx := AudioServer.get_bus_index(&"Master")
	var has_limiter := false
	for i in AudioServer.get_bus_effect_count(master_idx):
		if AudioServer.get_bus_effect(master_idx, i) is AudioEffectLimiter:
			has_limiter = true
	_assert(has_limiter, "Master bus must have an AudioEffectLimiter")

	var sfx_idx := AudioServer.get_bus_index(&"SFX")
	var has_lp := false
	var has_comp := false
	for i in AudioServer.get_bus_effect_count(sfx_idx):
		var fx := AudioServer.get_bus_effect(sfx_idx, i)
		if fx is AudioEffectLowPassFilter:
			has_lp = true
		elif fx is AudioEffectCompressor:
			has_comp = true
	_assert(has_lp, "SFX bus must have an AudioEffectLowPassFilter for Bullet Time")
	_assert(has_comp, "SFX bus must have an AudioEffectCompressor")


func _test_library_and_cues() -> void:
	var lib := ResourceLoader.load(AudioManager.DEFAULT_LIBRARY_PATH) as SfxLibrary
	_assert(lib != null, "sfx_library.tres must load cleanly")
	if lib == null:
		return
	lib.rebuild_index()
	var ids := lib.get_all_ids()
	_assert(ids.size() >= 35, "Expected >= 35 registered SFX cues, got %d" % ids.size())

	var required: Array[StringName] = [
		&"sword_swing_light", &"sword_swing_medium", &"sword_swing_heavy",
		&"sword_dash", &"dodge_whoosh", &"footstep",
		&"hit_melee", &"hit_heavy", &"hit_crit",
		&"player_hurt", &"player_death",
		&"block_raise", &"block_hit", &"parry_perfect",
		&"perfect_dodge", &"bullet_time_enter", &"bullet_time_exit",
		&"electric_charge", &"electric_strike", &"electric_chain",
		&"parry_shock_pulse", &"frost_hit", &"status_freeze", &"burn_pulse",
		&"reaction_shatter", &"reaction_plasma",
		&"enemy_attack", &"enemy_death", &"wave_start",
		&"xp_pickup", &"level_up",
		&"ui_hover", &"ui_click", &"ui_pause_open", &"ui_pause_close",
		&"card_draft_open", &"card_pick_normal", &"card_pick_rare", &"card_pick_red",
	]
	for req in required:
		var cue := lib.get_cue(req)
		_assert(cue != null, "Missing required cue: %s" % String(req))
		if cue != null:
			_assert(cue.has_valid_streams(), "Cue '%s' must have at least one valid AudioStream" % String(req))
			for s in cue.streams:
				if s != null:
					_assert(s.get_length() > 0.01, "Stream in cue '%s' must have non-zero length" % String(req))


func _test_manager_pooling_and_dsp() -> void:
	var audio := AudioManager.get_service(root)
	_assert(audio != null, "AudioManager autoload must be reachable")
	if audio == null:
		return

	audio.cue_played.connect(func(id: StringName, _p: Node) -> void:
		_played_cues.append(id)
	)
	audio.reset_cooldowns()

	# 2D playback
	var p2 := audio.play_ui(&"ui_click")
	_assert(p2 != null and p2 is AudioStreamPlayer, "play_ui should return AudioStreamPlayer")
	if p2 != null:
		_assert(p2.bus == &"UI", "play_ui must route to UI bus")

	# Anti-spam cooldown check (immediate second call blocked, ignore_cooldown passes)
	var blocked := audio.play_ui(&"ui_click")
	_assert(blocked == null, "Immediate duplicate ui_click should be suppressed by cooldown_sec")
	var forced := audio.play_ui(&"ui_click", {"ignore_cooldown": true})
	_assert(forced != null, "ignore_cooldown should bypass anti-spam gate")

	# 3D positional playback
	var pos := Vector3(4.5, 1.0, -3.2)
	var p3 := audio.play_at(&"hit_melee", pos, {"ignore_cooldown": true})
	_assert(p3 != null and p3 is AudioStreamPlayer3D, "play_at should return AudioStreamPlayer3D")
	if p3 != null:
		_assert(p3.global_position.distance_to(pos) < 0.01, "3D voice must be positioned at world_pos")
		_assert(p3.bus == &"SFX", "hit_melee must route to SFX bus")

	# Per-cue max_voices cap (parry_perfect max_voices = 2)
	audio.stop_all()
	for _i in 6:
		audio.play(&"parry_perfect", {"ignore_cooldown": true})
	_assert(audio.get_active_2d_count() <= 2, "parry_perfect max_voices=2 must cap active voices (got %d)" % audio.get_active_2d_count())

	# XP combo pitch ramp
	audio.reset_combo(&"xp_pickup")
	var xp1 := audio.play(&"xp_pickup", {"ignore_cooldown": true}) as AudioStreamPlayer
	var xp2 := audio.play(&"xp_pickup", {"ignore_cooldown": true}) as AudioStreamPlayer
	var xp3 := audio.play(&"xp_pickup", {"ignore_cooldown": true}) as AudioStreamPlayer
	_assert(xp1 != null and xp2 != null and xp3 != null, "xp_pickup voices should play")
	if xp1 and xp2 and xp3:
		_assert(xp3.pitch_scale > xp1.pitch_scale + 0.03, "XP combo pitch ramp must climb upward (p1=%.3f, p3=%.3f)" % [xp1.pitch_scale, xp3.pitch_scale])

	# Bullet Time low-pass DSP transition
	audio.set_bullet_time_active(true)
	for _f in 12:
		await process_frame
	_assert(audio.is_bullet_time_audio_active(), "Bullet Time audio state should be active")
	_assert(audio.get_sfx_lowpass_cutoff() < 12000.0, "Bullet Time must sweep SFX low-pass cutoff down (got %.1f Hz)" % audio.get_sfx_lowpass_cutoff())

	audio.set_bullet_time_active(false)
	for _f in 20:
		await process_frame
	_assert(not audio.is_bullet_time_audio_active(), "Bullet Time audio state should deactivate cleanly")
	_assert(audio.get_sfx_lowpass_cutoff() > 14000.0, "Exiting Bullet Time must sweep SFX low-pass cutoff back up (got %.1f Hz)" % audio.get_sfx_lowpass_cutoff())

	# Volume persistence round-trip on an isolated test file
	var test_cfg := "user://test_audio_settings.cfg"
	audio.set_bus_volume("SFX", 0.42)
	audio.set_bus_volume("UI", 0.67)
	_assert_approx(audio.get_bus_volume("SFX"), 0.42, 0.001, "SFX volume should update to 0.42")
	_assert(audio.save_settings(test_cfg) == OK, "save_settings should succeed")
	audio.set_bus_volume("SFX", 0.99)
	audio.load_settings(test_cfg)
	_assert_approx(audio.get_bus_volume("SFX"), 0.42, 0.001, "load_settings should restore SFX=0.42")
	_assert_approx(audio.get_bus_volume("UI"), 0.67, 0.001, "load_settings should restore UI=0.67")
	audio.set_bus_volume("SFX", 0.90)
	audio.set_bus_volume("UI", 0.85)
	var dir := DirAccess.open("user://")
	if dir and dir.file_exists("test_audio_settings.cfg"):
		dir.remove("test_audio_settings.cfg")


func _test_live_gameplay_and_ui_hooks() -> void:
	var dungeon_scene := load("res://world/levels/sample_dungeon.tscn") as PackedScene
	_assert(dungeon_scene != null, "sample_dungeon.tscn must load")
	if dungeon_scene == null:
		return

	var audio := AudioManager.get_service(root)
	var level := dungeon_scene.instantiate() as LevelSpawner
	root.add_child(level)
	await process_frame
	await process_frame

	_played_cues.clear()
	audio.reset_cooldowns()

	# 1. Player dodge & block
	level.player.start_dodge()
	_assert(_played_cues.has(&"dodge_whoosh"), "Player dodge should play dodge_whoosh")

	# End dodge quickly and block
	level.player._exit_current_state()
	level.player.state = Player3D.State.LOCOMOTION
	level.player.start_block(true)
	_assert(_played_cues.has(&"block_raise"), "Player block should play block_raise")
	level.player.stop_block()

	# 2. Player melee swing
	level.player.trigger_attack()
	for _i in 15:
		await physics_frame
	_assert(_played_cues.has(&"sword_swing_light"), "Combo 1 should trigger sword_swing_light")

	# 3. HitFeedback block/parry & bullet time hooks
	var fb := HitFeedbackService.get_service(level)
	_assert(fb != null, "HitFeedbackService must exist")
	if fb:
		fb.report_block(level.player.hitbox, level.player.hurtbox, false)
		_assert(_played_cues.has(&"block_hit"), "Normal block should trigger block_hit")
		audio.reset_cooldowns()
		fb.report_block(level.player.hitbox, level.player.hurtbox, true)
		_assert(_played_cues.has(&"parry_perfect"), "Perfect parry should trigger parry_perfect")

		fb.start_bullet_time(0.5, 0.25, 0.92)
		_assert(_played_cues.has(&"bullet_time_enter"), "Bullet Time start should trigger bullet_time_enter")
		fb.stop_bullet_time()
		_assert(_played_cues.has(&"bullet_time_exit"), "Bullet Time stop should trigger bullet_time_exit")

	# 4. XP pickup + level up + card draft + card pick
	var xp_needed := level.player.experience.xp_to_next + 20.0 if level.player.experience else 220.0
	var pickup := XpPickup3D.spawn(level, level.player.global_position + Vector3(0.5, 0.5, 0.0), xp_needed, level.player.global_position.y)
	pickup._pop(level.player)
	_assert(_played_cues.has(&"xp_pickup"), "XP pickup pop should trigger xp_pickup")
	_assert(_played_cues.has(&"level_up"), "Level-up should trigger level_up")
	_assert(_played_cues.has(&"card_draft_open"), "Opening CardDraftOverlay should trigger card_draft_open")

	var picked_ok := level.card_draft.pick_card_at(0)
	_assert(picked_ok, "Picking card 0 should succeed")
	var picked_card_sfx := _played_cues.has(&"card_pick_normal") or _played_cues.has(&"card_pick_rare") or _played_cues.has(&"card_pick_red")
	_assert(picked_card_sfx, "Picking a card should trigger card_pick_* cue")

	# 5. Pause menu open/close + volume slider hook
	level.pause_menu.set_paused(true)
	_assert(_played_cues.has(&"ui_pause_open"), "Opening PauseMenu should trigger ui_pause_open")
	level.pause_menu.set_paused(false)
	_assert(_played_cues.has(&"ui_pause_close"), "Closing PauseMenu should trigger ui_pause_close")

	level.queue_free()
	await process_frame
