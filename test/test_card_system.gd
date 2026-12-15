extends SceneTree

## Headless verification script for the XP, Armor, CardPool, CardLoadout,
## RedCardEffects, and CardDraftOverlay systems.
## Run with:
##   Godot_v4.8-stable_win64_console.exe --headless --path . --script res://test/test_card_system.gd

var _failures: Array[String] = []


func _init() -> void:
	call_deferred(&"_run_tests")


func _run_tests() -> void:
	_test_armor_and_dr_math()
	_test_card_pool_and_rarities()
	await _test_live_level_up_and_cards()

	if _failures.is_empty():
		print("PASS: All card system & combat math tests succeeded!")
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


func _test_armor_and_dr_math() -> void:
	var hc := HealthComponent.new()
	hc.max_health = 100.0
	hc.current_health = 100.0
	hc.armor = 30.0
	hc.armor_constant = 100.0

	# 20 * (100 / 130) = 15.3846 -> 84.6154 HP remaining
	hc.take_damage(20.0)
	_assert_approx(hc.last_damage_taken, 20.0 * (100.0 / 130.0), 0.01, "30 Armor should mitigate 20 dmg to ~15.38")
	_assert_approx(hc.current_health, 100.0 - (20.0 * 100.0 / 130.0), 0.01, "HP after 20 dmg at 30 Armor should be ~84.62")

	# Multiplicative DR stacks cleanly on top of Armor
	hc.damage_reduction_multiplier = 0.8 * 0.8 # Two 20% DR buffs = 36% DR (0.64 mult)
	var expected_mult := (100.0 / 130.0) * 0.64
	_assert_approx(hc.compute_mitigated_damage(100.0), 100.0 * expected_mult, 0.01, "Multiplicative DR should compose with hyperbolic Armor")
	hc.free()


func _test_card_pool_and_rarities() -> void:
	var pool := CardPool.create_default()
	_assert(pool.normal_cards.size() >= 5, "Expected >= 5 normal cards, got %d" % pool.normal_cards.size())
	_assert(pool.advanced_cards.size() >= 4, "Expected >= 4 advanced cards, got %d" % pool.advanced_cards.size())
	_assert(pool.legendary_cards.size() >= 3, "Expected >= 3 legendary cards, got %d" % pool.legendary_cards.size())
	_assert(pool.red_cards.size() >= 2, "Expected >= 2 red cards, got %d" % pool.red_cards.size())

	# Verify gradient accents exist for every tier
	for card in pool.get_all_cards():
		var grads := card.get_gradient_colors()
		_assert(grads.size() == 2, "Card %s must have 2 gradient colors" % card.title)
		_assert(not card.get_stat_lines().is_empty(), "Card %s must have stat lines" % card.title)

	# Roll 3 distinct cards
	var draft := pool.roll_draft(3, {}, true)
	_assert(draft.size() == 3, "roll_draft(3) should return 3 cards")
	_assert(draft[0].id != draft[1].id and draft[1].id != draft[2].id and draft[0].id != draft[2].id, "Drafted cards must be distinct")


func _test_live_level_up_and_cards() -> void:
	var dungeon_scene := load("res://world/levels/sample_dungeon.tscn") as PackedScene
	_assert(dungeon_scene != null, "sample_dungeon.tscn must load")
	if dungeon_scene == null:
		return

	var level := dungeon_scene.instantiate() as LevelSpawner
	root.add_child(level)
	await process_frame
	await process_frame

	_assert(level.player != null, "LevelSpawner should spawn player")
	_assert(level.hud != null, "LevelSpawner should spawn PlayerHud")
	_assert(level.card_draft != null, "LevelSpawner should spawn CardDraftOverlay")
	_assert(level.player.experience != null, "Player should have ExperienceComponent")
	_assert(level.player.cards != null, "Player should have CardLoadoutComponent")

	# Add XP enough to level up (105 XP >= 100 required)
	level.player.experience.add_xp(105.0)
	_assert(level.player.experience.level == 2, "Player should reach level 2")
	_assert_approx(level.player.experience.current_xp, 5.0, 0.01, "Overflow XP should carry over to 5")
	_assert(level.card_draft.is_draft_open(), "CardDraftOverlay should open on level-up")
	_assert(paused, "SceneTree should pause while card draft is open")
	_assert(level.card_draft.is_input_locked(), "CardDraftOverlay should lock interactive input briefly on open")
	_assert(not level.card_draft.pick_card_at(0, true), "Interactive click/key pick must be ignored during input lock")
	_assert(level.card_draft.is_draft_open(), "CardDraftOverlay should remain open after blocked accidental click")

	# Advance past input lock duration and pick card 0 interactively
	level.card_draft._process(level.card_draft.input_lock_duration + 0.05)
	_assert(not level.card_draft.is_input_locked(), "CardDraftOverlay should unlock after input_lock_duration")
	var picked_ok := level.card_draft.pick_card_at(0, true)
	_assert(picked_ok, "pick_card_at(0, true) should succeed after unlock")
	_assert(not level.card_draft.is_draft_open(), "CardDraftOverlay should close after picking")
	_assert(not paused, "SceneTree should unpause after picking")
	_assert(level.player.cards.collected_cards.size() == 1, "Player loadout should contain 1 picked card")

	# Test Bone Smashing specifically
	var bone_card := load("res://data/cards/normal/bone_smashing.tres") as CardData
	_assert(bone_card != null, "bone_smashing.tres must load")
	var armor_before := level.player.health.armor
	var dmg_mult_before := level.player.cards.melee_damage_multiplier
	level.player.cards.add_card(bone_card)
	_assert_approx(level.player.health.armor, armor_before + 15.0, 0.01, "Bone Smashing should add +15 Armor")
	_assert_approx(level.player.cards.melee_damage_multiplier, dmg_mult_before + 0.15, 0.01, "Bone Smashing should add +15% Melee Damage")

	# Test Red cards: Brainrot Overclock & Infinite Copium
	var brainrot := load("res://data/cards/red/brainrot_overclock.tres") as CardData
	var copium := load("res://data/cards/red/infinite_copium.tres") as CardData
	level.player.cards.add_card(brainrot)
	_assert_approx(level.player.health.armor, 0.0, 0.01, "Brainrot Overclock should force Armor to 0")
	_assert(level.player.cards.melee_damage_multiplier >= 3.0, "Brainrot Overclock should add +200% Melee Damage")
	_assert(level.player.cards.attack_speed_multiplier >= 2.0, "Brainrot Overclock should add +100% Attack Speed")

	level.player.cards.add_card(copium)
	_assert(level.player.cards.zero_dodge_cooldown and level.player.cards.free_sword_dash, "Infinite Copium should zero cooldowns & make Sword Dash free")

	# Test character swap persistence
	var count_before_swap := level.player.cards.collected_cards.size()
	var lvl_before_swap := level.player.experience.level
	level.swap_player_character()
	await process_frame
	_assert(level.player.cards.collected_cards.size() == count_before_swap, "Character swap must preserve collected cards")
	_assert(level.player.experience.level == lvl_before_swap, "Character swap must preserve player level")
	_assert(level.player.cards.free_sword_dash, "Character swap must preserve Red card effects")

	# Test uncapped scaling & Hold-Tab StatsOverlay
	var mega_card := CardData.new()
	mega_card.id = &"uncapped_test"
	mega_card.title = "Uncapped Test"
	mega_card.crit_chance = 2.0
	mega_card.crit_damage_percent = 0.5 # 2.0x crit damage total (base 1.5 + 0.5)
	mega_card.attack_speed_percent = 5.0
	mega_card.move_speed_percent = 4.0
	mega_card.lifesteal_percent = 1.5
	level.player.cards.add_card(mega_card)

	_assert(level.player.cards.crit_chance >= 2.0, "Crit chance must not be capped at 100%")
	_assert(level.player.cards.attack_speed_multiplier >= 6.0, "Attack speed must not be capped at 400%")
	_assert(level.player.cards.move_speed_multiplier >= 5.0, "Move speed must not be capped at 300%")
	_assert(level.player.cards.lifesteal_percent >= 1.5, "Lifesteal must not be capped at 100%")

	var hit_roll := level.player.cards.roll_melee_hit(10.0, 1.0)
	_assert(int(hit_roll.get("crit_tiers", 0)) >= 2, "Crit chance >= 200% should guarantee >= 2 crit tiers")

	_assert(level.hud.stats_overlay != null, "PlayerHud should own StatsOverlay")
	level.hud.stats_overlay.set_forced_visible(true)
	_assert(level.hud.stats_overlay.is_sheet_visible(), "StatsOverlay should be visible when shown")
	var crit_text := level.hud.stats_overlay.get_stat_value_text("crit_chance")
	var atk_spd_text := level.hud.stats_overlay.get_stat_value_text("attack_speed")
	_assert(crit_text.ends_with("%") and not crit_text.contains("/"), "Crit chance readout should show uncapped %% with no cap: %s" % crit_text)
	_assert(int(atk_spd_text.replace("%", "")) >= 600, "Attack speed readout should show uncapped >= 600%%, got %s" % atk_spd_text)
	level.hud.stats_overlay.set_forced_visible(false)
	_assert(not level.hud.stats_overlay.is_sheet_visible(), "StatsOverlay should hide when released")

	level.queue_free()
	await process_frame
