extends SceneTree

## Headless verification script for DevMenu (`~` toggle, Escape-style pause,
## full searchable & rarity-filterable card list, direct element infusions,
## finisher overrides, relics, and floor powerups).
##
## Run with:
##   Godot_v4.8-stable_win64_console.exe --headless --path . --script res://test/test_dev_menu.gd

var _failures: Array[String] = []


func _init() -> void:
	call_deferred(&"_run_tests")


func _run_tests() -> void:
	await _test_dev_menu()

	if _failures.is_empty():
		print("PASS: All DevMenu (~ toggle, pause, searchable cards, element & relic tools) tests succeeded!")
		quit(0)
	else:
		for msg in _failures:
			push_error("FAIL: " + msg)
		quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)


func _test_dev_menu() -> void:
	var dungeon_scene := load("res://world/levels/sample_dungeon.tscn") as PackedScene
	_assert(dungeon_scene != null, "sample_dungeon.tscn must load")
	if dungeon_scene == null:
		return

	var level := dungeon_scene.instantiate() as LevelSpawner
	root.add_child(level)
	await process_frame
	await process_frame

	var dev := level.dev_menu
	var player := level.player
	_assert(dev != null, "LevelSpawner must spawn DevMenu")
	_assert(not dev.is_menu_open(), "DevMenu must start closed")
	_assert(not paused, "Game must start unpaused")

	# 1. Simulate pressing ~ (KEY_QUOTELEFT) -> opens & pauses like PauseMenu
	Engine.time_scale = 0.5
	var tilde_ev := InputEventKey.new()
	tilde_ev.pressed = true
	tilde_ev.physical_keycode = KEY_QUOTELEFT
	tilde_ev.unicode = 126
	dev._input(tilde_ev)

	_assert(dev.is_menu_open(), "Pressing ~ must open DevMenu")
	_assert(paused, "Opening DevMenu must pause SceneTree")
	_assert(is_equal_approx(Engine.time_scale, 1.0), "Opening DevMenu must normalize Engine.time_scale to 1.0")
	_assert(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Opening DevMenu must make mouse visible")

	# 2. Full searchable & rarity-filterable card list
	var all_visible := dev.get_visible_cards()
	var pool_total := CardPool.create_default().get_all_cards().size()
	_assert(all_visible.size() == pool_total and pool_total >= 30,
		"DevMenu must list all cards in CardPool (%d vs %d)" % [all_visible.size(), pool_total])

	dev.set_card_search("thunder")
	var thunder_matches := dev.get_visible_cards()
	_assert(thunder_matches.size() >= 1, "Searching 'thunder' must match Thunder Step")
	var found_thunder := false
	for c in thunder_matches:
		if c.id == &"thunder_step":
			found_thunder = true
			break
	_assert(found_thunder, "Searching 'thunder' must include thunder_step")

	dev.set_card_search("", CardData.Rarity.RED)
	var red_matches := dev.get_visible_cards()
	_assert(red_matches.size() >= 3, "Filtering RED rarity must return all Red cards")
	for c in red_matches:
		_assert(c.rarity == CardData.Rarity.RED, "Rarity filter RED must only include RED cards")

	# Grant a card directly from DevMenu
	dev.set_card_search("high voltage")
	var hv_list := dev.get_visible_cards()
	_assert(hv_list.size() >= 1, "Searching 'high voltage' must find High Voltage")
	if not hv_list.is_empty():
		dev.grant_card(hv_list[0], 2)
		_assert(player.cards.get_card_stacks(hv_list[0]) == 2, "grant_card(card, 2) must grant 2 stacks")
		_assert(player.cards.bonus_lightning_bounces >= 4, "2x High Voltage must grant +4 Lightning Bounces")

	# 3. Direct Elemental Infusion controls (Sword + Aura + Projectile)
	dev.add_element_to_ability(&"sword", &"fire")
	dev.add_element_to_ability(&"sword", &"fire")
	_assert(player.cards.get_ability_infusion_info(&"sword")["id"] == &"wildfire",
		"Adding Fire + Fire to Sword in DevMenu must produce Wildfire Mastery")

	dev.add_element_to_ability(&"burn_aura", &"lightning")
	dev.add_element_to_ability(&"burn_aura", &"poison")
	_assert(player.cards.get_ability_infusion_info(&"burn_aura")["id"] == &"toxic_current",
		"Adding Lightning + Poison to Burn Aura must produce Toxic Current Compound")

	dev.equip_aux_weapon(&"arcane_volley")
	dev.add_element_to_ability(&"arcane_volley", &"frost")
	dev.add_element_to_ability(&"arcane_volley", &"fire")
	_assert(player.cards.get_ability_infusion_info(&"arcane_volley")["id"] == &"thermal_shock",
		"Adding Frost + Fire to Blade Volley must produce Thermal Shock Compound")

	dev.set_combo3_finisher(&"frost_nova")
	_assert(player.cards.combo_finisher_id == &"frost_nova", "DevMenu must override Combo 3 Finisher")

	# 4. Grant Relic & trigger Floor Powerup
	var relics := RelicLoadoutComponent.load_all_default_relics()
	_assert(not relics.is_empty(), "Default relics must exist")
	dev.grant_relic(relics[0])
	_assert(player.relics.collected_relics.size() == 1, "DevMenu grant_relic must add relic to player")

	dev.trigger_floor_powerup(&"frenzy", false)
	_assert(player.powerups.has_buff(&"frenzy"), "DevMenu activate frenzy must apply Frenzy buff")
	dev.trigger_floor_powerup(&"shield", true)
	_assert(get_nodes_in_group(&"floor_powerups").size() >= 1, "DevMenu spawn powerup orb must spawn FloorPowerup3D")

	# 5. Pressing ~ again closes DevMenu and restores unpaused state & saved time_scale
	dev._input(tilde_ev)
	_assert(not dev.is_menu_open(), "Pressing ~ again must close DevMenu")
	_assert(not paused, "Closing DevMenu must unpause SceneTree")
	_assert(is_equal_approx(Engine.time_scale, 0.5), "Closing DevMenu must restore saved Engine.time_scale")
	Engine.time_scale = 1.0

	level.queue_free()
	await process_frame
