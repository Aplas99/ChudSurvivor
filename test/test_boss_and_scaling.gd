extends SceneTree

## Headless verification for Boss Monsters & Exponential Combat Scaling (10s -> 100s -> 10Ks -> 100Ks -> Millions -> 1 Billion+).
## Run with:
##   Godot_v4.8-stable_win64_console.exe --headless --path . --script res://test/test_boss_and_scaling.gd

var _failures: Array[String] = []


func _init() -> void:
	call_deferred(&"_run_tests")


func _run_tests() -> void:
	_test_number_formatter()
	_test_exponential_curves()
	await _test_live_boss_and_billion_damage()

	if _failures.is_empty():
		print("PASS: All Boss Monster & exponential billion-damage scaling tests succeeded!")
		quit(0)
	else:
		for msg in _failures:
			push_error("FAIL: " + msg)
		quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)


func _test_number_formatter() -> void:
	_assert(CombatScaling.format_number(12.0) == "12", "Format 12")
	_assert(CombatScaling.format_number(450.0) == "450", "Format 450")
	_assert(CombatScaling.format_number(14500.0) == "14.5K", "Format 14.5K")
	_assert(CombatScaling.format_number(250000.0) == "250K", "Format 250K")
	_assert(CombatScaling.format_number(2450000.0) == "2.45M", "Format 2.45M")
	_assert(CombatScaling.format_number(1250000000.0) == "1.25B", "Format 1.25B")


func _test_exponential_curves() -> void:
	# Player base sword (12.0) across levels:
	# Lv 1: 10s, Lv 3: 100s (Combo 3), Lv 10: 10Ks, Lv 13: 100Ks, Lv 16: Millions
	var base := 12.0
	var lv1_hit := base * CombatScaling.get_player_power_multiplier(1)
	var lv3_finisher := base * 1.95 * CombatScaling.get_player_power_multiplier(3)
	var lv10_hit := base * CombatScaling.get_player_power_multiplier(10)
	var lv13_hit := base * CombatScaling.get_player_power_multiplier(13)
	var lv16_hit := base * CombatScaling.get_player_power_multiplier(16)

	_assert(lv1_hit >= 10.0 and lv1_hit < 30.0, "Lv 1 hit should start in the 10s, got %.1f" % lv1_hit)
	_assert(lv3_finisher >= 100.0 and lv3_finisher < 500.0, "Lv 3 Combo 3 should enter the 100s, got %.1f" % lv3_finisher)
	_assert(lv10_hit >= 10_000.0 and lv10_hit < 100_000.0, "Lv 10 hit should reach 10,000s, got %.1f" % lv10_hit)
	_assert(lv13_hit >= 100_000.0 and lv13_hit < 1_000_000.0, "Lv 13 hit should reach 100,000s, got %.1f" % lv13_hit)
	_assert(lv16_hit >= 1_000_000.0, "Lv 16 hit should reach Millions, got %.1f" % lv16_hit)

	# Enemy & Boss HP curves
	var w1_hp := 65.0 * CombatScaling.get_enemy_hp_multiplier(1, 1)
	var w3_hp := 65.0 * CombatScaling.get_enemy_hp_multiplier(3, 3)
	var boss_w3_hp := CombatScaling.get_boss_max_health(65.0, 3, 3)
	var boss_w6_hp := CombatScaling.get_boss_max_health(65.0, 6, 6)
	var boss_w9_hp := CombatScaling.get_boss_max_health(65.0, 9, 10)

	_assert(w1_hp < 100.0, "Wave 1 zombie HP should start in the 10s, got %.1f" % w1_hp)
	_assert(w3_hp >= 100.0 and w3_hp < 1000.0, "Wave 3 zombie HP should be in the 100s, got %.1f" % w3_hp)
	_assert(boss_w3_hp >= 5_000.0, "Wave 3 Boss HP must be in the thousands, got %.1f" % boss_w3_hp)
	_assert(boss_w6_hp >= 100_000.0, "Wave 6 Boss HP must reach hundreds of thousands, got %.1f" % boss_w6_hp)
	_assert(boss_w9_hp >= 1_000_000.0, "Wave 9 Boss HP must reach millions, got %.1f" % boss_w9_hp)


func _test_live_boss_and_billion_damage() -> void:
	var dungeon_scene := load("res://world/levels/sample_dungeon.tscn") as PackedScene
	_assert(dungeon_scene != null, "sample_dungeon.tscn must load")
	if dungeon_scene == null:
		return

	var level := dungeon_scene.instantiate() as LevelSpawner
	root.add_child(level)
	await process_frame
	await process_frame

	var player := level.player
	var spawner := level.enemy_spawner
	_assert(player != null and spawner != null and level.hud != null, "Level must spawn player, EnemySpawner, and PlayerHud")
	if player == null or spawner == null:
		return

	# 1. Spawn a Wave 6 Boss Monster (hundreds of thousands of HP, >2x bigger, visible world HP bar + HUD bar)
	var boss := spawner.spawn_boss_now(6, 6)
	await process_frame
	_assert(boss != null, "EnemySpawner.spawn_boss_now must spawn BossMonster3D")
	if boss == null:
		return
	_assert(boss.boss_scale >= 2.0, "Boss must be >= 2.0x bigger than base zombies, got %.2f" % boss.boss_scale)
	_assert(boss.health.max_health >= 100_000.0, "Wave 6 Boss must have >= 100,000 HP, got %.1f" % boss.health.max_health)
	_assert(boss.world_health_bar != null and boss.world_health_bar.is_inside_tree(), "Boss must have visible world-space BossHealthBar3D")
	_assert(spawner.get_primary_boss() == boss, "EnemySpawner.get_primary_boss must track the live boss")

	# 2. Verify peak endgame build hits >= 1 BILLION damage!
	var compound := load("res://data/cards/legendary/exponential_gains.tres") as CardData
	var billions := load("res://data/cards/red/billion_must_crit.tres") as CardData
	var brainrot := load("res://data/cards/red/brainrot_overclock.tres") as CardData
	_assert(compound != null and billions != null and brainrot != null, "Endgame scaling cards must load")

	# Simulate Lv 18 endgame build with stacked Compound Interest + Billions Must Crit + Brainrot Overclock
	player.experience.import_state({"level": 18, "current_xp": 0.0, "xp_to_next": 5000.0, "xp_gain_multiplier": 1.0})
	player.cards.add_card(brainrot)
	player.cards.add_card(compound)
	player.cards.add_card(compound)
	player.cards.add_card(billions)
	player.cards.add_card(billions)

	var roll := player.cards.roll_melee_hit(player.weapon.base_damage, 1.95)
	var rolled_dmg := float(roll.get("damage", 0.0))
	_assert(rolled_dmg >= 1_000_000_000.0, "Endgame peak build Combo 3 must exceed 1 Billion damage, got %s (%.0f)" % [
		CombatScaling.format_number(rolled_dmg), rolled_dmg
	])

	# Verify DamageNumber3D renders 1B+ safely with zero int overflow
	var dmg_lbl := DamageNumber3D.spawn(level, boss.global_position + Vector3(0.0, 2.0, 0.0), rolled_dmg, 1.75)
	_assert(dmg_lbl.text.ends_with("B") or dmg_lbl.text.ends_with("T"), "Billion damage number should format with B/T suffix, got '%s'" % dmg_lbl.text)

	# 3. Slay the boss and confirm clean boss_defeated tracking & HUD bar clear
	var defeated_flag := [false]
	spawner.boss_defeated.connect(func(_b: BossMonster3D) -> void:
		defeated_flag[0] = true)
	boss.health.take_damage(rolled_dmg, null)
	_assert(boss.health.is_dead(), "1B+ hit must slay the boss")
	_assert(defeated_flag[0], "EnemySpawner must emit boss_defeated when boss dies")
	_assert(spawner.get_primary_boss() == null, "Primary boss must clear after boss death")

	level.queue_free()
	await process_frame
