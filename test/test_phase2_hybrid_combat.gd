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

	# Element gating: elemental enhancement cards must NOT be eligible until that element is unlocked
	var gated_before := pool._eligible_in_bucket(pool.advanced_cards, {}, {}, {}, 2, {})
	for c in gated_before:
		_assert(c.required_element.is_empty(), "Element enhancement '%s' must not be offered before element unlock" % c.title)
	var eligible_lightning := pool._eligible_in_bucket(pool.advanced_cards, {}, {}, {}, 2, {&"lightning": true})
	var found_stormcaller := false
	for c in eligible_lightning:
		if c.id == &"stormcaller":
			found_stormcaller = true
			break
	_assert(found_stormcaller, "Stormcaller enhancement must become eligible after unlocking Lightning via Mr. Electric")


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

	# 4. Verify single Legendary Element-Unlock cards decouple elements from weapon mechanics
	# (Cold Shoulder = Frost, Let Him Cook = Fire, Toxic Chat = Poison, Mr. Electric = Lightning)
	var frost_elem_card := load("res://data/cards/legendary/cold_shoulder.tres") as CardData
	var fire_elem_card := load("res://data/cards/legendary/let_him_cook.tres") as CardData
	var poison_elem_card := load("res://data/cards/legendary/toxic_chat.tres") as CardData
	var lightning_elem_card := load("res://data/cards/legendary/mr_electric.tres") as CardData
	var instant_fin_card := load("res://data/cards/legendary/instant_transmission.tres") as CardData
	_assert(frost_elem_card != null and fire_elem_card != null and poison_elem_card != null and lightning_elem_card != null and instant_fin_card != null,
		"All 4 Legendary element-unlock cards and instant_transmission card must load")
	_assert(lightning_elem_card.rarity == CardData.Rarity.LEGENDARY and lightning_elem_card.max_stacks == 2,
		"Mr. Electric must be a Legendary Dual-Infusion unlock card (max_stacks = 2 for Mastery)")

	# Baseline Attack_3 stays clean Physical cleave (no default lightning)
	var base_atk3 := player.weapon.combo_attacks[2]
	_assert(base_atk3.vfx == null and base_atk3.status_element.is_empty() and base_atk3.is_heavy_finisher,
		"Baseline Attack_3 must be pure heavy Physical cleave without default Lightning")

	# Frost element unlock -> Frost Nova Combo 3 finisher
	player.cards.add_card(frost_elem_card)
	_assert(player.cards.weapon_infusion == &"frost" and player.cards.combo_finisher_id == &"frost_nova",
		"Cold Shoulder must infuse &'frost' and derive &'frost_nova' Combo 3")
	var frost_ov := ComboFinisherRegistry.build_override_attack(base_atk3, &"frost_nova")
	_assert(frost_ov.vfx is FrostNovaFinisherVfxData, "frost_nova override must use FrostNovaFinisherVfxData")
	z1.status.chill = 0.0
	z1.status.freeze_timer = 0.0
	z1.global_position = player.global_position + Vector3(0.0, 0.0, 1.5)
	player.facing_dir = Vector3.BACK
	frost_ov.vfx.on_attack_trigger(player, frost_ov, player.time, null)
	_assert(z1.status.chill > 0.0 or z1.status.is_frozen(), "Frost Nova trigger must apply AoE Chill/Freeze to nearby enemies")

	# Fire element unlock -> Flame Slam Combo 3 finisher
	player.cards.add_card(fire_elem_card)
	_assert(player.cards.weapon_infusion == &"fire" and player.cards.combo_finisher_id == &"flame_slam",
		"Let Him Cook must infuse &'fire' and derive &'flame_slam' Combo 3")
	var flame_ov := ComboFinisherRegistry.build_override_attack(base_atk3, &"flame_slam")
	_assert(flame_ov.vfx is FlameSlamFinisherVfxData, "flame_slam override must use FlameSlamFinisherVfxData")
	z1.status.burn_stacks = 0
	z1.status.burn_timer = 0.0
	z2.status.burn_stacks = 0
	z2.status.burn_timer = 0.0
	z2.global_position = z1.global_position + Vector3(3.0, 0.0, 0.0)
	flame_ov.vfx.on_attack_trigger(player, flame_ov, player.time, null)
	_assert(z1.status.is_burning(), "Flame Slam trigger must ignite enemies in slam zone")
	_assert(z2.status.is_burning(), "Flame Slam trigger must spread Burn to nearby enemies via DoT spread")

	# Poison element unlock -> Venom Rend Combo 3 finisher
	player.cards.add_card(poison_elem_card)
	_assert(player.cards.weapon_infusion == &"poison" and player.cards.combo_finisher_id == &"venom_rend",
		"Toxic Chat must infuse &'poison' and derive &'venom_rend' Combo 3")
	var venom_ov := ComboFinisherRegistry.build_override_attack(base_atk3, &"venom_rend")
	_assert(venom_ov.vfx is VenomRendFinisherVfxData, "venom_rend override must use VenomRendFinisherVfxData")
	z1.status.shock_stacks = 0
	z1.status.shock_timer = 0.0
	venom_ov.vfx.on_attack_trigger(player, venom_ov, player.time, null)
	_assert(z1.status.is_poisoned() and z1.status.is_shocked() and z1.get_node_or_null(^"ShadowVfx") != null,
		"Venom Rend trigger must attach ShadowVfx, apply Poison, and apply corrosive vulnerability")

	# 5. Perfect-Dodge Instant Finisher: jumps straight from combo_index 0 to Combo 3 using Mr. Electric's Lightning!
	player.cards.add_card(lightning_elem_card)
	player.cards.add_card(instant_fin_card)
	_assert(player.cards.weapon_infusion == &"lightning" and player.cards.combo_finisher_id == &"lightning_strike",
		"Mr. Electric must infuse &'lightning' and derive &'lightning_strike' Combo 3")
	_assert(not player.next_attack_is_finisher, "next_attack_is_finisher should start false")

	# Wait for any prior dodge to return to LOCOMOTION, clear Bullet Time lockout, then trigger a fresh Perfect Dodge
	z1.stagger(5.0)
	z2.stagger(5.0)
	for _f in 60:
		await physics_frame
		if player.state == Player3D.State.LOCOMOTION and player.defense._dodge_rearm_timer <= 0.0:
			break
	player.defense.update_timers(player.defense.perfect_dodge_rearm + 0.1)
	feedback.reset_time_scale()
	player.start_dodge()
	await physics_frame
	player.hurtbox.receive_hit(z1.attack_hitbox)
	_assert(player.next_attack_is_finisher, "Perfect Dodge with Nothing Personnel card must set next_attack_is_finisher = true")
	feedback.stop_bullet_time()

	# Wait for dodge to finish back into LOCOMOTION, verify _combo_index == 0, then trigger next attack -> jumps straight to Combo 3!
	for _f in 60:
		await physics_frame
		if player.state == Player3D.State.LOCOMOTION and player.defense._dodge_rearm_timer <= 0.0:
			break
	player._combo_index = 0
	player.trigger_attack()
	await physics_frame
	_assert(player.state == Player3D.State.ATTACK, "Triggering attack after Perfect Dodge must enter ATTACK state")
	_assert(not player.next_attack_is_finisher, "Entering instant finisher must consume next_attack_is_finisher flag")
	_assert(player._current_attack != null and player._current_attack.is_heavy_finisher,
		"Instant finisher must jump straight to Combo 3 (is_heavy_finisher = true)")
	_assert(player._current_attack != null and player._current_attack.vfx is ElectricFinisherVfxData,
		"Instant finisher must fire the currently equipped swappable finisher (ElectricFinisherVfxData)")

	# 6. Verify live C character swap preserves passives & active Combo 3 finisher cleanly
	level.swap_player_character()
	await process_frame
	var swapped := level.player
	_assert(swapped.passives != null, "Swapped player must have PassiveLoadoutComponent")
	_assert(swapped.passives.has_passive(&"frost_orbit") and swapped.passives.has_passive(&"burn_aura"),
		"Live character swap must preserve Frost Orbit & Burn Aura")
	_assert(swapped.passives.get_child_count() == 2,
		"Swapped player must have exactly 2 passive nodes (no duplicates), got %d" % swapped.passives.get_child_count())
	_assert(swapped.cards.combo_finisher_id == &"lightning_strike",
		"Live character swap must preserve equipped combo_finisher_id")

	# 7. Verify StatsOverlay displays new scaling, active element, reaction, and finisher rows
	level.hud.stats_overlay.set_forced_visible(true)
	_assert(level.hud.stats_overlay.get_stat_value_text("projectiles") == "+1", "StatsOverlay must show +1 Projectiles")
	_assert(level.hud.stats_overlay.get_stat_value_text("lightning_bounces") == "+3", "StatsOverlay must show +3 Lightning Bounces (Thunder Step + High Voltage)")
	_assert(level.hud.stats_overlay.get_stat_value_text("active_element") == "Lightning", "StatsOverlay must show Active Element = Lightning")
	_assert(level.hud.stats_overlay.get_stat_value_text("combo_finisher") == "Lightning Strike", "StatsOverlay must show equipped Combo 3 Finisher")
	level.hud.stats_overlay.set_forced_visible(false)

	level.queue_free()
	await process_frame
