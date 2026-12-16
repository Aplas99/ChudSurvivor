extends SceneTree

## Headless verification script for `feature/updating-cards-powerups`:
## - InfusionRegistry: 4 Masteries + 6 Compound Infusions
## - Per-ability 2-slot Dual Infusions on Sword & Aux Weapons
## - Strict 1-Aura + 1-Projectile Aux weapon cap + ArcaneVolley3D
## - Aux Weapon Milestone Infusion Drafts (Level 3 & Level 6)
## - Megabonk-style Temporary Floor Powerups (Frenzy, Mana Surge, Shield, XP Vacuum)
## - 3D Dungeon Relic Shrines + Persistent Relics (Offensive Defense, Parry Capacitor, Glass Prism)
## - Live C-swap persistence of Infusions, Relics, and Powerup buffs
##
## Run with:
##   Godot_v4.8-stable_win64_console.exe --headless --path . --script res://test/test_cards_powerups_infusions.gd

var _failures: Array[String] = []


func _init() -> void:
	call_deferred(&"_run_tests")


func _run_tests() -> void:
	_test_infusion_registry()
	_test_category_slot_cap_in_pool()
	await _test_live_infusions_powerups_and_relics()

	if _failures.is_empty():
		print("PASS: All Dual Infusions, 1-Aura/1-Projectile, Floor Powerups & Relic Shrine tests succeeded!")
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


func _test_infusion_registry() -> void:
	# 4 Masteries
	_assert(InfusionRegistry.resolve([&"fire", &"fire"])["id"] == &"wildfire", "Fire+Fire must resolve to Wildfire")
	_assert(InfusionRegistry.resolve([&"frost", &"frost"])["id"] == &"absolute_zero", "Frost+Frost must resolve to Absolute Zero")
	_assert(InfusionRegistry.resolve([&"lightning", &"lightning"])["id"] == &"thunderstorm", "Lightning+Lightning must resolve to Thunderstorm")
	_assert(InfusionRegistry.resolve([&"poison", &"poison"])["id"] == &"pandemic", "Poison+Poison must resolve to Pandemic")

	# 6 Compound Infusions (order-independent)
	_assert(InfusionRegistry.resolve([&"fire", &"lightning"])["id"] == &"plasma_infusion", "Fire+Lightning -> Plasma")
	_assert(InfusionRegistry.resolve([&"lightning", &"fire"])["id"] == &"plasma_infusion", "Lightning+Fire -> Plasma")
	_assert(InfusionRegistry.resolve([&"fire", &"frost"])["id"] == &"thermal_shock", "Fire+Frost -> Thermal Shock")
	_assert(InfusionRegistry.resolve([&"fire", &"poison"])["id"] == &"brimstone", "Fire+Poison -> Brimstone")
	_assert(InfusionRegistry.resolve([&"frost", &"lightning"])["id"] == &"superconductor", "Frost+Lightning -> Superconductor")
	_assert(InfusionRegistry.resolve([&"frost", &"poison"])["id"] == &"cryotoxin", "Frost+Poison -> Cryotoxin")
	_assert(InfusionRegistry.resolve([&"lightning", &"poison"])["id"] == &"toxic_current", "Lightning+Poison -> Toxic Current")


func _test_category_slot_cap_in_pool() -> void:
	var pool := CardPool.create_default()
	var frost_orbit_card := load("res://data/cards/normal/personal_space.tres") as CardData
	var dagger_fan_card := load("res://data/cards/normal/dagger_fan.tres") as CardData
	var burn_aura_card := load("res://data/cards/normal/hot_take.tres") as CardData
	_assert(frost_orbit_card != null and dagger_fan_card != null and burn_aura_card != null, "Aux weapon cards must load")

	# Owning Frost Orbit (Projectile) must block Blade Volley (2nd Projectile) while allowing Burn Aura (Aura)
	var owned_p := {&"frost_orbit": 1}
	_assert(PassiveLoadoutComponent.has_category_filled(owned_p, &"arcane_volley"),
		"Owning frost_orbit must fill projectile category for arcane_volley")
	_assert(not PassiveLoadoutComponent.has_category_filled(owned_p, &"burn_aura"),
		"Owning frost_orbit must NOT block burn_aura (aura category)")
	_assert(not PassiveLoadoutComponent.has_category_filled(owned_p, &"frost_orbit"),
		"Owning frost_orbit must still allow upgrading frost_orbit")

	# CardPool eligibility must reject dagger_fan once frost_orbit is owned
	for _i in 30:
		var offer := pool.roll_draft(3, {}, true, owned_p, 2, false, {})
		for c in offer:
			_assert(c.id != &"dagger_fan", "CardPool must not offer Blade Volley when Frost Orbit already fills Projectile slot")


func _test_live_infusions_powerups_and_relics() -> void:
	var dungeon_scene := load("res://world/levels/sample_dungeon.tscn") as PackedScene
	_assert(dungeon_scene != null, "sample_dungeon.tscn must load")
	if dungeon_scene == null:
		return

	var level := dungeon_scene.instantiate() as LevelSpawner
	root.add_child(level)
	await process_frame
	await process_frame

	var player := level.player
	_assert(player != null, "Player must spawn")
	_assert(player.relics != null, "Player must have RelicLoadoutComponent")
	_assert(player.powerups != null, "Player must have PowerupBuffComponent")

	# 1. Sword Dual Infusions (Mr. Electric + Let Him Cook -> Plasma)
	var mr_elec := load("res://data/cards/legendary/mr_electric.tres") as CardData
	var cook := load("res://data/cards/legendary/let_him_cook.tres") as CardData
	player.cards.add_card(mr_elec)
	player.cards.add_card(cook)
	var sword_info := player.cards.get_ability_infusion_info(&"sword")
	_assert(sword_info["id"] == &"plasma_infusion", "Mr. Electric + Let Him Cook must infuse Sword with Plasma, got %s" % [sword_info])

	# 2. Category cap: equip Burn Aura (Aura) + Blade Volley (Projectile), reject Frost Orbit (2nd Projectile)
	var burn_card := load("res://data/cards/normal/hot_take.tres") as CardData
	var volley_card := load("res://data/cards/normal/dagger_fan.tres") as CardData
	var orbit_card := load("res://data/cards/normal/personal_space.tres") as CardData
	player.cards.add_card(burn_card)
	player.cards.add_card(volley_card)
	_assert(player.passives.get_passive_in_category(&"aura") == &"burn_aura", "Aura slot should hold burn_aura")
	_assert(player.passives.get_passive_in_category(&"projectile") == &"arcane_volley", "Projectile slot should hold arcane_volley")
	_assert(not player.passives.can_accept(&"frost_orbit"), "Cannot equip 2nd projectile passive once arcane_volley is equipped")

	# 3. Milestone Infusion Draft on Aux Weapon at Level 3 & Level 6
	player.cards.add_card(volley_card) # Lv 2
	_assert(not level.card_draft.is_draft_open(), "Lv 2 should not open milestone infusion draft yet")
	player.cards.add_card(volley_card) # Lv 3 -> Milestone Slot 1!
	_assert(level.card_draft.is_draft_open() and level.card_draft.get_draft_mode() == &"infusion",
		"Level 3 Aux weapon must open Elemental Infusion draft")
	level.card_draft.pick_card_at(0)
	_assert(player.cards.get_ability_infusions(&"arcane_volley").size() == 1,
		"Picking milestone infusion slot 1 must add 1 element to arcane_volley")

	player.cards.add_card(volley_card) # Lv 4
	player.cards.add_card(volley_card) # Lv 5
	player.cards.add_card(volley_card) # Lv 6 -> Milestone Slot 2!
	_assert(level.card_draft.is_draft_open() and level.card_draft.get_draft_mode() == &"infusion",
		"Level 6 Aux weapon must open 2nd Elemental Infusion draft")
	level.card_draft.pick_card_at(0)
	_assert(player.cards.get_ability_infusions(&"arcane_volley").size() == 2,
		"Picking milestone infusion slot 2 must create 2-element Mastery/Compound on arcane_volley")
	_assert(not level.card_draft.is_draft_open(), "Draft overlay should close after picking")

	# 4. Temporary Floor Powerups: Frenzy, Mana Surge, Shield, XP Vacuum
	var base_spd := player._get_effective_move_speed()
	var base_atk := player._get_attack_speed_multiplier()
	player.powerups.activate_powerup(&"frenzy")
	_assert(player._get_effective_move_speed() > base_spd * 1.25, "Frenzy must boost move speed")
	_assert(player._get_attack_speed_multiplier() > base_atk * 1.5, "Frenzy must boost attack speed")

	player.powerups.activate_powerup(&"mana_surge")
	_assert(player.powerups.is_mana_free(), "Mana Surge must make skills free")

	player.powerups.activate_powerup(&"shield")
	var hp_before := player.health.current_health
	player.health.take_damage(25.0)
	_assert_approx(player.health.current_health, hp_before, 0.01, "Aegis Shield must absorb incoming damage before HP")

	var far_xp := XpPickup3D.spawn(level, player.global_position + Vector3(30.0, 0.0, 30.0), 15.0, 0.0)
	await process_frame
	player.powerups.activate_powerup(&"xp_vacuum")
	_assert(far_xp.get_state() == XpPickup3D.State.LIFT or far_xp.get_state() == XpPickup3D.State.FLY,
		"XP Vacuum must immediately trigger collect() on distant XP pickups")

	# 5. 3D Relic Shrines + Persistent Relics (Offensive Defense + Parry Capacitor + Glass Prism)
	var shrines := get_nodes_in_group(&"relic_shrines")
	_assert(shrines.size() >= 1, "LevelSpawner should spawn RelicShrine3D instances on walkable tiles")
	if not shrines.is_empty():
		var shrine := shrines[0] as RelicShrine3D
		_assert(shrine.interact(player), "Interacting with RelicShrine3D should succeed")
		_assert(level.card_draft.is_draft_open() and level.card_draft.get_draft_mode() == &"relic",
			"Opening RelicShrine3D must open Relic draft overlay")
		level.card_draft.pick_card_at(0)
		_assert(player.relics.collected_relics.size() == 1, "Picking a relic must add it to RelicLoadoutComponent")

	var off_def := load("res://data/relics/offensive_defense.tres") as RelicData
	var parry_cap := load("res://data/relics/parry_capacitor.tres") as RelicData
	var glass_prism := load("res://data/relics/glass_prism.tres") as RelicData
	var bone := load("res://data/cards/normal/bone_smashing.tres") as CardData
	player.cards.add_card(bone) # +15 Armor
	var dmg_mult_before := player.cards.melee_damage_multiplier
	player.relics.add_relic(off_def)
	_assert(player.cards.melee_damage_multiplier > dmg_mult_before + 0.10,
		"Offensive Defense must convert Armor into +1%% melee damage per Armor")

	player.relics.add_relic(parry_cap)
	player.relics.notify_parry()
	_assert(player.relics.parry_capacitor_charged, "Parry Capacitor must charge on parry")
	_assert_approx(player.relics.consume_hit_damage_multiplier(null), 1.75, 0.01, "Parry Capacitor must grant 1.75x next hit")

	var proj_before := player.cards.bonus_projectiles
	player.relics.add_relic(glass_prism)
	_assert(player.cards.bonus_projectiles == proj_before + 1, "Glass Prism must grant +1 Projectile")

	# 6. Live C character swap preserves Aux infusions, Relics, and Powerup buffs
	var relics_before_swap := player.relics.collected_relics.size()
	var volley_inf_before := player.cards.get_ability_infusions(&"arcane_volley").size()
	level.swap_player_character()
	await process_frame
	var swapped := level.player
	_assert(swapped.relics.collected_relics.size() == relics_before_swap, "C-swap must preserve collected Relics")
	_assert(swapped.cards.get_ability_infusions(&"arcane_volley").size() == volley_inf_before, "C-swap must preserve Aux weapon infusions")
	_assert(swapped.powerups.has_buff(&"frenzy"), "C-swap must preserve active Floor Powerup buffs")

	level.queue_free()
	await process_frame
