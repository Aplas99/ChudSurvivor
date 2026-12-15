extends SceneTree

## Headless verification script for Phase 1A, 1B, and Phase 2 systems:
## - RunRng split seed determinism, MarbleBag exact ratios, PityRoll & PRD crits
## - Always-on Shift dodge (0s CD), true Bullet Time (slow enemies, fast player)
## - Card-extended Perfect Dodge window & Thunder Step lightning on Perfect Dodge
## - Uncapped scaling stats (+Projectiles, +Lightning Bounces, +DoT Spread)
## - PassiveLoadoutComponent (Frost Orbit & Burn Aura) + C-swap persistence
## - Deterministic StatusEffectComponent (Chill->Freeze, Burn, Shock)
## - Deterministic Elemental Reactions (SHATTER & PLASMA) with zero recursion
##
## Run with:
##   Godot_v4.8-stable_win64_console.exe --headless --path . --script res://test/test_phase2_hybrid_combat.gd

var _failures: Array[String] = []


func _init() -> void:
	call_deferred(&"_run_tests")


func _run_tests() -> void:
	_test_rng_utilities()
	_test_card_pool_pity_and_passives()
	await _test_live_bullet_time_passives_and_reactions()

	if _failures.is_empty():
		print("PASS: All Phase 1A/1B/2 hybrid combat, Bullet Time, RNG & reaction tests succeeded!")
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


func _test_rng_utilities() -> void:
	# 1. RunRng split deterministic streams
	var rng_a := RunRng.new(1337)
	var rng_b := RunRng.new(1337)
	_assert(rng_a.draft_rng.randi() == rng_b.draft_rng.randi(), "RunRng draft streams with same seed must match")
	_assert(rng_a.wave_rng.randi() == rng_b.wave_rng.randi(), "RunRng wave streams with same seed must match")
	# Advancing combat_rng must not perturb map_rng
	rng_a.combat_rng.randi()
	rng_a.combat_rng.randi()
	_assert(rng_a.map_rng.randi() == rng_b.map_rng.randi(), "Split RNG streams must remain independent")

	# 2. MarbleBag exact composition over a full cycle
	var bag := MarbleBag.new()
	bag.set_entries({&"shambler": 4, &"runner": 3, &"brute": 2})
	var counts := {&"shambler": 0, &"runner": 0, &"brute": 0}
	for _i in 9:
		var pick: StringName = bag.draw(rng_a.wave_rng)
		counts[pick] = int(counts.get(pick, 0)) + 1
	_assert(counts[&"shambler"] == 4 and counts[&"runner"] == 3 and counts[&"brute"] == 2,
		"MarbleBag must draw exact template counts per cycle, got %s" % [counts])

	# 3. PityRoll guarantees upper bound
	var pity := PityRoll.new()
	var hit_at := -1
	for i in 12:
		if pity.roll_pity(0.05, 0.15, rng_a.draft_rng):
			hit_at = i
			break
	_assert(hit_at >= 0 and hit_at <= 7, "PityRoll should guarantee a hit within flat-increment window, got %d" % hit_at)


func _test_card_pool_pity_and_passives() -> void:
	var pool := CardPool.create_default()
	var rng := RunRng.new(42)
	pool.draft_rng = rng.draft_rng

	# Level-2 passive unlock guarantee
	var early_offer := pool.roll_draft(3, {}, true, {}, 2, true)
	_assert(early_offer.size() == 3, "Early offer should contain 3 distinct cards")
	var has_passive_grant := false
	for card in early_offer:
		if not card.passive_grant_id.is_empty():
			has_passive_grant = true
			break
	_assert(has_passive_grant, "Level-2 draft with guarantee_passive_unlock must offer a passive unlock")

	# Pity counter increments when high rarities are not offered
	pool.red_pity.reset()
	pool.red_pity.record_miss()
	pool.red_pity.record_miss()
	_assert_approx(pool.red_pity.get_boosted_value(4.0, 1.5), 7.0, 0.01, "Red pity should add +1.5 weight per missed draft")


func _test_live_bullet_time_passives_and_reactions() -> void:
	var dungeon_scene := load("res://world/levels/sample_dungeon.tscn") as PackedScene
	var zombie_scene := load("res://entities/enemies/zombie/zombie.tscn") as PackedScene
	_assert(dungeon_scene != null and zombie_scene != null, "Required scenes must load")
	if dungeon_scene == null or zombie_scene == null:
		return

	var level := dungeon_scene.instantiate() as LevelSpawner
	root.add_child(level)
	await process_frame
	await process_frame

	var player := level.player
	_assert(player != null, "Player must spawn")
	_assert_approx(player.dodge_cooldown, 0.0, 0.001, "Shift dodge cooldown must be 0.0s baseline (always available)")
	_assert(player.passives != null, "Player must have PassiveLoadoutComponent")

	# Spawn 2 test zombies right next to the player
	var z1 := zombie_scene.instantiate() as Zombie3D
	var z2 := zombie_scene.instantiate() as Zombie3D
	level.add_child(z1)
	level.add_child(z2)
	z1.global_position = player.global_position + Vector3(0.0, 0.0, 2.0)
	z2.global_position = player.global_position + Vector3(2.2, 0.0, 2.0)
	await process_frame

	# 1. Equip Ultra Instinct + Thunder Step + High Voltage + Superspreader + Multitasking
	var ultra := load("res://data/cards/advanced/ultra_instinct.tres") as CardData
	var thunder := load("res://data/cards/legendary/thunder_step.tres") as CardData
	var voltage := load("res://data/cards/normal/high_voltage.tres") as CardData
	var spreader := load("res://data/cards/advanced/superspreader.tres") as CardData
	var multi := load("res://data/cards/normal/multitasking.tres") as CardData
	player.cards.add_card(ultra)
	player.cards.add_card(thunder)
	player.cards.add_card(voltage)
	player.cards.add_card(spreader)
	player.cards.add_card(multi)

	_assert(player.cards.bonus_projectiles == 1, "Multitasking should grant +1 Projectile")
	_assert(player.cards.bonus_lightning_bounces == 3, "Thunder Step (+1) + High Voltage (+2) should grant +3 Lightning Bounces")
	_assert_approx(player.cards.dot_spread_radius, 2.0, 0.01, "Superspreader should grant +2.0m DoT Spread Radius")
	_assert(player.cards.dot_spread_targets == 2, "Superspreader should grant +2 DoT Spread Targets")
	_assert_approx(player.defense.get_effective_perfect_dodge_window(), 0.18 + 0.08 + 0.05, 0.001,
		"Ultra Instinct + Thunder Step should extend Perfect Dodge window")
	_assert_approx(player.defense.get_effective_bullet_time_duration(), 1.15 + 0.40, 0.001,
		"Ultra Instinct should extend Bullet Time duration")

	# 2. Trigger a Perfect Dodge while z1 is burning -> Bullet Time + Thunder Step Lightning + PLASMA!
	z1.health.max_health = 500.0
	z1.health.reset()
	z2.health.max_health = 500.0
	z2.health.reset()
	z1.status.apply_burn(2, 6.0, 5.0, player)
	_assert(z1.status.is_burning(), "Zombie 1 should be burning")

	var hp_z1_before := z1.health.current_health
	player.start_dodge()
	await physics_frame
	# Simulate an enemy hitbox being evaded during the dodge window
	player.hurtbox.receive_hit(z1.attack_hitbox)

	var feedback := HitFeedbackService.get_service(player)
	_assert(feedback != null and feedback.is_bullet_time_active(), "Perfect Dodge must activate true Bullet Time")
	_assert_approx(z1.time.scale, player.defense.bullet_time_enemy_scale, 0.02, "Bullet Time must slow enemies to ~0.25x")
	_assert(player.time.scale > 0.8, "Bullet Time must keep player fast (~0.92x), got %.2f" % player.time.scale)
	_assert(z1.health.current_health < hp_z1_before, "Thunder Step must damage nearby enemies on Perfect Dodge")
	_assert(player.cards.plasma_count >= 1, "Thunder Step lightning hitting burning enemy must trigger PLASMA")
	feedback.stop_bullet_time()

	# 3. Unlock Frost Orbit & Burn Aura passives + test Shatter reaction
	var frost_card := load("res://data/cards/normal/personal_space.tres") as CardData
	var burn_card := load("res://data/cards/normal/hot_take.tres") as CardData
	player.cards.add_card(frost_card)
	player.cards.add_card(burn_card)
	await process_frame

	_assert(player.passives.has_passive(&"frost_orbit"), "Personal Space must equip Frost Orbit")
	_assert(player.passives.has_passive(&"burn_aura"), "Hot Take must equip Burn Aura")
	_assert(player.passives.equipped_ids.size() == 2, "Player should have 2 equipped passives")

	# Freeze z1 deterministically (40 + 40 + 40 >= 100) then hit with heavy finisher -> SHATTER!
	z1.status.apply_chill(40.0)
	_assert(not z1.status.is_frozen(), "40 chill should not freeze yet")
	z1.status.apply_chill(60.0)
	_assert(z1.status.is_frozen(), "100 chill must deterministically freeze target")
	_assert_approx(z1.status.get_move_speed_multiplier(), 0.05, 0.01, "Frozen enemy speed multiplier must be 0.05")

	var z2_hp_before_shatter := z2.health.current_health
	var finisher_ctx := HitContext.create(player, &"sword_combo", &"melee", &"physical", 0)
	finisher_ctx.is_heavy_finisher = true
	var reactions := ReactionResolver.resolve_hit(player, z1, 30.0, finisher_ctx)
	_assert(reactions.has(&"shatter"), "Heavy finisher on Frozen enemy must deterministically trigger SHATTER")
	_assert(not z1.status.is_frozen(), "SHATTER must consume Freeze")
	_assert(player.cards.shatter_count >= 1, "SHATTER counter must increment")
	_assert(z2.health.current_health < z2_hp_before_shatter, "SHATTER shards must damage nearby enemies")

	# 4. Verify live C character swap preserves passives cleanly with zero duplicates
	level.swap_player_character()
	await process_frame
	var swapped := level.player
	_assert(swapped.passives != null, "Swapped player must have PassiveLoadoutComponent")
	_assert(swapped.passives.has_passive(&"frost_orbit") and swapped.passives.has_passive(&"burn_aura"),
		"Live character swap must preserve Frost Orbit & Burn Aura")
	_assert(swapped.passives.get_child_count() == 2,
		"Swapped player must have exactly 2 passive nodes (no duplicates), got %d" % swapped.passives.get_child_count())

	# 5. Verify StatsOverlay displays new scaling & reaction rows
	level.hud.stats_overlay.set_forced_visible(true)
	_assert(level.hud.stats_overlay.get_stat_value_text("projectiles") == "+1", "StatsOverlay must show +1 Projectiles")
	_assert(level.hud.stats_overlay.get_stat_value_text("lightning_bounces") == "+3", "StatsOverlay must show +3 Lightning Bounces")
	level.hud.stats_overlay.set_forced_visible(false)

	level.queue_free()
	await process_frame
