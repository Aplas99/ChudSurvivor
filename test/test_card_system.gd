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

	# Verify 4 Legendary Element-Unlock cards, gated Enhancement cards, and Flow State are registered
	var all_ids: Dictionary[StringName, bool] = {}
	for c in pool.get_all_cards():
		all_ids[c.id] = true
	for expected_id: StringName in [
		&"mr_electric", &"let_him_cook", &"cold_shoulder", &"toxic_chat",
		&"stormcaller", &"glacial_cleave", &"cinder_slam", &"venom_rend", &"flow_state",
	]:
		_assert(all_ids.has(expected_id), "CardPool must register card '%s'" % String(expected_id))

	# Verify elemental enhancement cards are gated behind unlocking their element
	var no_elem_draft := pool.roll_draft(3, {}, true, {}, 2, false, {})
	for c in no_elem_draft:
		_assert(c.required_element.is_empty(), "No element-gated enhancement should roll before unlocking an element: %s" % c.title)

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

	# Verify smoothed polynomial XP curve (200 + 85*(lvl-1) + 20*(lvl-1)^2)
	_assert_approx(level.player.experience.xp_to_next, 200.0, 0.01, "Level 1->2 should require 200 XP")
	_assert_approx(level.player.experience.get_xp_required_for_level(2), 305.0, 0.01, "Level 2->3 should require 305 XP")
	_assert_approx(level.player.experience.get_xp_required_for_level(20), 9035.0, 0.01, "Level 20->21 should stay smoothly reachable at 9035 XP")

	# Verify base ManaComponent regen (1.3 MP/s) & percentage MP/HP regen cards
	_assert_approx(level.player.mana.regen_per_second, 1.3, 0.01, "Base ManaComponent regen should be 1.3 MP/s")
	var hydrated := load("res://data/cards/normal/hydrated_king.tres") as CardData
	var grass := load("res://data/cards/normal/touch_grass.tres") as CardData
	_assert(hydrated != null and grass != null, "hydrated_king.tres and touch_grass.tres must load")
	_assert_approx(hydrated.mana_regen_percent, 0.2, 0.001, "Hydrated King should grant +20% MP regen")
	_assert(grass.hp_regen_percent > 0.0, "Touch Grass should grant percentage HP regen")

	# Verify stronger base zombie stats & wave + player-level scaling
	var zombie_scene := load("res://entities/enemies/zombie/zombie.tscn") as PackedScene
	_assert(zombie_scene != null, "zombie.tscn must load")
	var base_zombie := zombie_scene.instantiate() as Zombie3D
	level.add_child(base_zombie)
	await process_frame
	_assert_approx(base_zombie.attack_damage, 13.0, 0.01, "Base Zombie3D attack_damage should be 13.0")
	_assert_approx(base_zombie.health.max_health, 65.0, 0.01, "Base Zombie3D max_health should be 65.0")
	_assert_approx(base_zombie.xp_reward, 24.0, 0.01, "Base Zombie3D xp_reward should be 24.0")

	# Add XP enough to level up with +5 overflow (205 XP >= 200 required)
	level.player.experience.add_xp(level.player.experience.xp_to_next + 5.0)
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

	# Test EnemySpawner wave + player-level scaling at Wave 2, Player Level 2
	var scaled_zombie := zombie_scene.instantiate() as Zombie3D
	level.add_child(scaled_zombie)
	await process_frame
	if level.enemy_spawner != null:
		var prev_wave := level.enemy_spawner.current_wave
		level.enemy_spawner.current_wave = 2
		var shambler_var := {"name": "Shambler", "scale": 1.0, "hp_mult": 1.0, "speed_mult": 1.0, "damage_mult": 1.0, "xp_mult": 1.0, "tint": Color.WHITE}
		level.enemy_spawner._apply_variant(scaled_zombie, shambler_var)
		# Wave 2, Level 2 exponential HP scaling via CombatScaling + steady enemy damage curve
		var expected_hp := roundf(65.0 * CombatScaling.get_enemy_hp_multiplier(2, 2))
		var expected_dmg := roundf(13.0 * 1.08 * 1.10 * 10.0) / 10.0
		_assert_approx(scaled_zombie.health.max_health, expected_hp, 0.5, "Enemy HP should scale with wave & player level")
		_assert_approx(scaled_zombie.attack_damage, expected_dmg, 0.1, "Enemy damage should scale with wave & player level")
		level.enemy_spawner.current_wave = prev_wave
	base_zombie.queue_free()
	scaled_zombie.queue_free()

	# Test percentage MP regen and percentage HP regen ticks
	var mp_mult_before := level.player.cards.mana_regen_multiplier
	level.player.cards.add_card(hydrated)
	_assert_approx(level.player.cards.mana_regen_multiplier, mp_mult_before + 0.2, 0.001, "Hydrated King should add +20% MP regen multiplier")
	var expected_mp_regen := (1.3 + level.player.cards.bonus_mana_regen) * level.player.cards.mana_regen_multiplier
	_assert_approx(level.player.mana.regen_per_second, expected_mp_regen, 0.01, "ManaComponent regen_per_second should scale by percentage")

	var hp_regen_before := level.player.health.hp_regen_percent
	level.player.cards.add_card(grass)
	_assert_approx(level.player.health.hp_regen_percent, hp_regen_before + grass.hp_regen_percent, 0.001, "Touch Grass should push hp_regen_percent to HealthComponent")
	level.player.health.current_health = level.player.health.max_health * 0.5
	var hp_before_tick := level.player.health.current_health
	level.player.health._physics_process(1.0)
	_assert_approx(level.player.health.current_health, hp_before_tick + level.player.health.max_health * level.player.health.hp_regen_percent, 0.05,
		"HealthComponent should regenerate hp_regen_percent * max_health per second")

	# Test single Legendary Element-Unlock cards (Mr. Electric, Let Him Cook, Cold Shoulder, Toxic Chat)
	# decoupling elements from weapon mechanics + element-gated enhancements + Flow State
	var mr_electric := load("res://data/cards/legendary/mr_electric.tres") as CardData
	var let_him_cook := load("res://data/cards/legendary/let_him_cook.tres") as CardData
	var cold_shoulder := load("res://data/cards/legendary/cold_shoulder.tres") as CardData
	var toxic_chat := load("res://data/cards/legendary/toxic_chat.tres") as CardData
	var stormcaller := load("res://data/cards/advanced/stormcaller.tres") as CardData
	var glacial := load("res://data/cards/advanced/glacial_cleave.tres") as CardData
	var cinder := load("res://data/cards/advanced/cinder_slam.tres") as CardData
	var venom := load("res://data/cards/advanced/venom_rend.tres") as CardData
	var flow_state := load("res://data/cards/legendary/flow_state.tres") as CardData
	_assert(mr_electric != null and let_him_cook != null and cold_shoulder != null and toxic_chat != null,
		"All 4 Legendary Element-Unlock cards must load")
	_assert(stormcaller != null and glacial != null and cinder != null and venom != null and flow_state != null,
		"All 4 Elemental Enhancement cards and Flow State must load")
	_assert(stormcaller.required_element == &"lightning" and glacial.required_element == &"frost" and cinder.required_element == &"fire" and venom.required_element == &"poison",
		"Elemental enhancement cards must be gated by required_element")

	# Choosing each Legendary element automatically drives Combo 3's element
	level.player.cards.add_card(cold_shoulder)
	_assert(level.player.cards.weapon_infusion == &"frost" and level.player.cards.combo_finisher_id == &"frost_nova",
		"Cold Shoulder must infuse Frost and derive Frost Nova Combo 3")
	level.player.cards.add_card(let_him_cook)
	_assert(level.player.cards.weapon_infusion == &"fire" and level.player.cards.combo_finisher_id == &"flame_slam",
		"Let Him Cook must infuse Fire and derive Flame Slam Combo 3")
	level.player.cards.add_card(toxic_chat)
	_assert(level.player.cards.weapon_infusion == &"poison" and level.player.cards.combo_finisher_id == &"venom_rend",
		"Toxic Chat must infuse Poison and derive Venom Rend Combo 3")
	level.player.cards.add_card(mr_electric)
	_assert(level.player.cards.weapon_infusion == &"lightning" and level.player.cards.combo_finisher_id == &"lightning_strike",
		"Mr. Electric must infuse Lightning and derive Lightning Strike Combo 3")
	_assert(level.player.cards.has_element(&"lightning"), "Mr. Electric must unlock &'lightning' element for future enhancement cards")

	# Normal Combo 1 attack should now be infused with Lightning (decoupled from Combo 3)
	level.player._combo_index = 0
	level.player.next_attack_is_finisher = false
	level.player.trigger_attack()
	await physics_frame
	await physics_frame
	_assert(level.player._current_attack != null and level.player._current_attack.element == &"lightning",
		"Mr. Electric must imbue normal Combo 1 attacks with Lightning")
	level.player._finish_attack()

	# Enhancement card (Stormcaller) boosts Lightning bounces without overriding element ownership
	var bounces_before := level.player.cards.bonus_lightning_bounces
	level.player.cards.add_card(stormcaller)
	_assert(level.player.cards.bonus_lightning_bounces == bounces_before + 2,
		"Stormcaller enhancement should add +2 Lightning Bounces")

	# Flow State primes next attack to jump straight to Combo 3 using whatever element is active (Lightning -> Lightning Strike)
	level.player.cards.add_card(flow_state)
	_assert(level.player.cards.has_trigger_effect(&"perfect_dodge_finisher"), "Flow State must register perfect_dodge_finisher trigger")
	level.player.next_attack_is_finisher = false
	level.player.cards.notify_perfect_dodge(level.player, null)
	_assert(level.player.next_attack_is_finisher, "Flow State Perfect Dodge must arm next_attack_is_finisher")
	level.player._combo_index = 0
	level.player.trigger_attack()
	await physics_frame
	await physics_frame
	_assert(not level.player.next_attack_is_finisher, "Attacking with Flow State primed must consume next_attack_is_finisher")
	_assert(level.player._current_attack != null and level.player._current_attack.is_heavy_finisher,
		"Flow State primed attack must immediately trigger Combo 3 Finisher")
	_assert(level.player._current_attack != null and level.player._current_attack.vfx is ElectricFinisherVfxData,
		"Flow State primed Combo 3 must use the player's active element finisher (Mr. Electric -> Lightning Strike)")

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
