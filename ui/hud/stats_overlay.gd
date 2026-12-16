class_name StatsOverlay
extends CanvasLayer

## Hold-Tab character stat sheet displaying all current live stat levels
## (with no stat caps) and collected cards with rarity accents.
## Runs with PROCESS_MODE_ALWAYS on layer 60 so players can inspect stats both
## during live combat and while the level-up card draft is open.

@export var player: Player3D

var _forced_visible: bool = false
var _root: Control
var _header_sub: Label
var _offense_rows: Dictionary[String, Label] = {}
var _defense_rows: Dictionary[String, Label] = {}
var _utility_rows: Dictionary[String, Label] = {}
var _cards_flow: HFlowContainer
var _no_cards_label: Label
var _last_card_count: int = -1


func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_root.visible = false


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.physical_keycode == KEY_TAB:
			get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	var should_show := _forced_visible or Input.is_physical_key_pressed(KEY_TAB)
	if not is_instance_valid(player):
		_root.visible = false
		return
	_root.visible = should_show
	if should_show:
		refresh()


func set_forced_visible(enabled: bool) -> void:
	_forced_visible = enabled
	_root.visible = enabled and is_instance_valid(player)
	if _root.visible:
		refresh()


func is_sheet_visible() -> bool:
	return _root != null and _root.visible


func get_stat_value_text(stat_key: String) -> String:
	if _offense_rows.has(stat_key):
		return _offense_rows[stat_key].text
	if _defense_rows.has(stat_key):
		return _defense_rows[stat_key].text
	if _utility_rows.has(stat_key):
		return _utility_rows[stat_key].text
	return ""


func refresh() -> void:
	if not is_instance_valid(player):
		return

	var cards := player.cards
	var health := player.health
	var mana := player.mana
	var xp := player.experience

	var lvl := xp.level if xp else 1
	var total_cards := cards.collected_cards.size() if cards else 0
	_header_sub.text = "LEVEL %d   •   %d CARDS COLLECTED   •   RELEASE TAB TO CLOSE" % [lvl, total_cards]

	# --- Offense ---
	var base_dmg := player.weapon.base_damage if player.weapon else 18.0
	var flat_dmg := cards.melee_damage_flat if cards else 0.0
	var dmg_mult := cards.melee_damage_multiplier if cards else 1.0
	var eff_dmg := cards.get_effective_melee_damage(base_dmg) if cards else base_dmg
	var atk_spd := cards.attack_speed_multiplier if cards else 1.0
	var crit_chance := cards.crit_chance if cards else 0.0
	var crit_dmg := cards.crit_damage_multiplier if cards else 1.5
	var kb_mult := cards.knockback_multiplier if cards else 1.0
	var lifesteal := cards.lifesteal_percent if cards else 0.0
	var proj := cards.bonus_projectiles if cards else 0
	var bounces := cards.bonus_lightning_bounces if cards else 0
	var spread_r := cards.dot_spread_radius if cards else 0.0
	var spread_t := cards.dot_spread_targets if cards else 0

	var exp_mult := cards.exponential_damage_multiplier if cards else 1.0
	_offense_rows["melee_damage"].text = "%s  (×%s power)" % [
		CombatScaling.format_number(eff_dmg),
		CombatScaling.format_number(exp_mult) if exp_mult >= 1000.0 else ("%.1f" % exp_mult),
	]
	_offense_rows["melee_mult"].text = "%d%%" % roundi(dmg_mult * 100.0)
	_offense_rows["attack_speed"].text = "%d%%" % roundi(atk_spd * 100.0)
	_offense_rows["crit_chance"].text = "%d%%" % roundi(crit_chance * 100.0)
	_offense_rows["crit_damage"].text = "%d%%" % roundi(crit_dmg * 100.0)
	_offense_rows["knockback"].text = "%d%%" % roundi(kb_mult * 100.0)
	_offense_rows["lifesteal"].text = "%d%%" % roundi(lifesteal * 100.0)
	_offense_rows["projectiles"].text = "+%d" % proj
	_offense_rows["lightning_bounces"].text = "+%d" % bounces
	_offense_rows["dot_spread"].text = "+%.1fm / +%d" % [spread_r, spread_t]
	var active_elem: StringName = cards.weapon_infusion if cards else &""
	_offense_rows["active_element"].text = ComboFinisherRegistry.get_element_display_name(active_elem)
	var finisher_id: StringName = cards.get_effective_combo_finisher_id() if cards else &""
	_offense_rows["combo_finisher"].text = ComboFinisherRegistry.get_display_name(finisher_id)

	# --- Defense & Vitals ---
	if health:
		var armor_dr := (1.0 - health.get_armor_damage_multiplier()) * 100.0
		var mult_dr := cards.get_multiplicative_dr_percent() if cards else 0.0
		var total_dr := health.get_damage_reduction_percent()
		_defense_rows["health"].text = "%d  (Current: %d)" % [roundi(health.max_health), roundi(health.current_health)]
		_defense_rows["hp_regen"].text = "%.1f%%/s  (%.1f)" % [health.hp_regen_percent * 100.0, health.get_hp_regen_per_second()]
		_defense_rows["armor"].text = "%.0f" % health.armor
		_defense_rows["armor_dr"].text = "%.1f%%" % armor_dr
		_defense_rows["mult_dr"].text = "%.1f%%" % mult_dr
		_defense_rows["total_dr"].text = "%.1f%%" % total_dr
		_defense_rows["effective_hp"].text = CombatScaling.format_number(health.get_effective_health())
	else:
		for key: String in _defense_rows:
			_defense_rows[key].text = "-"

	# --- Mobility & Utility ---
	var eff_speed := cards.get_effective_move_speed() if cards else player.move_speed
	var speed_mult := cards.move_speed_multiplier if cards else 1.0
	var dodge_cd := 0.0 if (cards and cards.zero_dodge_cooldown) else player.dodge_cooldown
	var dash_cd := 0.0 if (cards and cards.zero_sword_dash_cooldown) else player.sword_dash_cooldown
	var dash_mp := 0.0 if (cards and cards.free_sword_dash) else player.sword_dash_mana_cost

	_utility_rows["move_speed"].text = "%.2f m/s  (%d%%)" % [eff_speed, roundi(speed_mult * 100.0)]
	if mana:
		var mp_regen_mult := cards.mana_regen_multiplier if cards else 1.0
		_utility_rows["mana"].text = "%d  (Current: %d)" % [roundi(mana.max_mana), roundi(mana.current_mana)]
		_utility_rows["mana_regen"].text = "%.2f /s  (%d%%)" % [mana.regen_per_second, roundi(mp_regen_mult * 100.0)]
	else:
		_utility_rows["mana"].text = "-"
		_utility_rows["mana_regen"].text = "-"
	if xp:
		_utility_rows["xp"].text = "%d / %d" % [roundi(xp.current_xp), roundi(xp.xp_to_next)]
		_utility_rows["xp_gain"].text = "%d%%" % roundi(xp.xp_gain_multiplier * 100.0)
	else:
		_utility_rows["xp"].text = "-"
		_utility_rows["xp_gain"].text = "100%"
	_utility_rows["dodge_cd"].text = "%.2f s" % dodge_cd
	var dodge_win := player.defense.get_effective_perfect_dodge_window() if player.defense else 0.18
	var bt_dur := player.defense.get_effective_bullet_time_duration() if player.defense else 1.15
	_utility_rows["dodge_window"].text = "%.2f s  •  BT %.2f s" % [dodge_win, bt_dur]
	_utility_rows["dash_cost"].text = "%.2f s  •  %d MP" % [dash_cd, roundi(dash_mp)]
	var shatters := cards.shatter_count if cards else 0
	var plasmas := cards.plasma_count if cards else 0
	_utility_rows["reactions"].text = "Shatter %d  •  Plasma %d" % [shatters, plasmas]
	var sword_inf := String(cards.get_ability_infusion_info(&"sword").get("name", "Uninfused")) if cards else "Uninfused"
	var relic_count := player.relics.collected_relics.size() if player.relics else 0
	_utility_rows["infusions"].text = "Sword: %s  •  Relics: %d" % [sword_inf, relic_count]

	# Rebuild collected card pills only when card count changes
	if total_cards != _last_card_count:
		_last_card_count = total_cards
		_rebuild_cards_list(cards)


func _rebuild_cards_list(loadout: CardLoadoutComponent) -> void:
	for child in _cards_flow.get_children():
		child.queue_free()

	if loadout == null or loadout.collected_cards.is_empty():
		_no_cards_label.visible = true
		return

	_no_cards_label.visible = false
	var seen: Dictionary[StringName, bool] = {}
	for card in loadout.collected_cards:
		if card == null:
			continue
		var key := card.id if not card.id.is_empty() else StringName(card.title.to_snake_case())
		if seen.has(key):
			continue
		seen[key] = true
		var stacks := loadout.get_card_stacks(card)
		_cards_flow.add_child(_create_card_pill(card, stacks))


func _create_card_pill(card: CardData, stacks: int) -> PanelContainer:
	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	var grads := card.get_gradient_colors()
	style.bg_color = grads[0].lerp(grads[1], 0.55).darkened(0.45)
	style.bg_color.a = 0.92
	style.border_color = card.get_border_color()
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	pill.add_theme_stylebox_override("panel", style)

	var lbl := Label.new()
	lbl.text = "%s  x%d" % [card.title, stacks] if stacks > 1 else card.title
	var settings := LabelSettings.new()
	settings.font_size = 12
	settings.font_color = Color(1.0, 0.98, 0.96, 0.96)
	settings.outline_size = 2
	settings.outline_color = Color(0.04, 0.02, 0.06, 0.9)
	lbl.label_settings = settings
	pill.add_child(lbl)
	return pill


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "StatsOverlayRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.02, 0.05, 0.58)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(780, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.07, 0.07, 0.11, 0.95)
	panel_style.border_color = Color(0.42, 0.56, 0.84, 0.85)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(14)
	panel_style.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	panel_style.shadow_size = 18
	panel_style.content_margin_left = 26
	panel_style.content_margin_right = 26
	panel_style.content_margin_top = 20
	panel_style.content_margin_bottom = 22
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 14)
	main_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(main_vbox)

	# Header
	var header_lbl := Label.new()
	header_lbl.text = "CURRENT COMBAT STATS"
	header_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var h_settings := LabelSettings.new()
	h_settings.font_size = 24
	h_settings.font_color = Color(1.0, 0.94, 0.76, 1.0)
	h_settings.outline_size = 5
	h_settings.outline_color = Color(0.04, 0.02, 0.06, 0.95)
	header_lbl.label_settings = h_settings
	main_vbox.add_child(header_lbl)

	_header_sub = Label.new()
	_header_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sub_settings := LabelSettings.new()
	sub_settings.font_size = 12
	sub_settings.font_color = Color(0.72, 0.78, 0.88, 0.9)
	_header_sub.label_settings = sub_settings
	main_vbox.add_child(_header_sub)

	var divider := HSeparator.new()
	main_vbox.add_child(divider)

	# 3-column stat grid
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 24)
	cols.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_vbox.add_child(cols)

	_build_section(cols, "OFFENSE", Color(0.98, 0.52, 0.36), [
		["melee_damage", "Melee Hit"],
		["melee_mult", "Melee Damage"],
		["attack_speed", "Attack Speed"],
		["crit_chance", "Crit Chance"],
		["crit_damage", "Crit Damage"],
		["knockback", "Knockback"],
		["lifesteal", "Lifesteal"],
		["projectiles", "Bonus Projectiles"],
		["lightning_bounces", "Lightning Bounces"],
		["dot_spread", "DoT Spread"],
		["active_element", "Active Element"],
		["combo_finisher", "Combo 3 Finisher"],
	], _offense_rows)

	_build_section(cols, "DEFENSE", Color(0.42, 0.74, 0.98), [
		["health", "Max HP"],
		["hp_regen", "HP Regen"],
		["armor", "Armor"],
		["armor_dr", "Armor Mitigation"],
		["mult_dr", "Multiplicative DR"],
		["total_dr", "Total Reduction"],
		["effective_hp", "Effective HP"],
	], _defense_rows)

	_build_section(cols, "UTILITY", Color(0.54, 0.90, 0.68), [
		["move_speed", "Move Speed"],
		["mana", "Max MP"],
		["mana_regen", "MP Regen"],
		["xp", "XP Progress"],
		["xp_gain", "XP Gain"],
		["dodge_cd", "Dodge Cooldown"],
		["dodge_window", "Perfect Dodge"],
		["dash_cost", "Sword Dash"],
		["reactions", "Reactions"],
		["infusions", "Infusion & Relics"],
	], _utility_rows)

	var divider2 := HSeparator.new()
	main_vbox.add_child(divider2)

	var cards_header := Label.new()
	cards_header.text = "ACTIVE CARDS"
	var ch_settings := LabelSettings.new()
	ch_settings.font_size = 13
	ch_settings.font_color = Color(0.88, 0.84, 0.96, 0.95)
	cards_header.label_settings = ch_settings
	main_vbox.add_child(cards_header)

	_no_cards_label = Label.new()
	_no_cards_label.text = "No cards picked yet — level up to draft your first buff."
	var nc_settings := LabelSettings.new()
	nc_settings.font_size = 12
	nc_settings.font_color = Color(0.62, 0.65, 0.74, 0.85)
	_no_cards_label.label_settings = nc_settings
	main_vbox.add_child(_no_cards_label)

	_cards_flow = HFlowContainer.new()
	_cards_flow.add_theme_constant_override("h_separation", 8)
	_cards_flow.add_theme_constant_override("v_separation", 8)
	_cards_flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_vbox.add_child(_cards_flow)


func _build_section(
		parent: Node,
		title: String,
		accent: Color,
		entries: Array,
		target_map: Dictionary[String, Label]
) -> void:
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 6)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(vbox)

	var sec_lbl := Label.new()
	sec_lbl.text = title
	var sec_settings := LabelSettings.new()
	sec_settings.font_size = 13
	sec_settings.font_color = accent
	sec_lbl.label_settings = sec_settings
	vbox.add_child(sec_lbl)

	for pair in entries:
		var key: String = pair[0]
		var label_text: String = pair[1]
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(row)

		var name_lbl := Label.new()
		name_lbl.text = label_text
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var name_settings := LabelSettings.new()
		name_settings.font_size = 13
		name_settings.font_color = Color(0.76, 0.80, 0.88, 0.9)
		name_lbl.label_settings = name_settings
		row.add_child(name_lbl)

		var val_lbl := Label.new()
		val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var val_settings := LabelSettings.new()
		val_settings.font_size = 13
		val_settings.font_color = Color(1.0, 1.0, 1.0, 0.98)
		val_lbl.label_settings = val_settings
		row.add_child(val_lbl)

		target_map[key] = val_lbl
