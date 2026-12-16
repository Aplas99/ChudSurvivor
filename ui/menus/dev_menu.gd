class_name DevMenu
extends CanvasLayer

## In-game Developer Debug Menu (Toggle with ~ / `).
## Pauses the game identically to PauseMenu (saving/restoring Engine.time_scale
## and Input.mouse_mode). Provides:
##   1. Full searchable & rarity-filterable Card list (+1 / +3 grant, XP/Level triggers)
##   2. Direct Elemental Infusion controls (Fire / Frost / Lightning / Poison) for
##      Sword, Aura, and Projectile Aux Weapons + Combo 3 Finisher overrides
##   3. Searchable Dungeon Relics & Temporary Floor Powerups (activate or spawn)
##   4. Combat & World sandbox controls (God Mode, Bullet Time, Spawn Zombies/Boss, Wave+)

signal opened
signal closed

const RARITY_ALL := -1

var level_spawner: LevelSpawner
var card_pool: CardPool
var god_mode: bool = false

var _is_open: bool = false
var _saved_paused: bool = false
var _saved_time_scale: float = 1.0
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE

var _all_cards: Array[CardData] = []
var _all_relics: Array[RelicData] = []
var _card_search_text: String = ""
var _card_rarity_filter: int = RARITY_ALL
var _relic_search_text: String = ""

var _root: Control
var _tabs: TabContainer
var _status_label: Label
var _card_search_edit: LineEdit
var _card_count_label: Label
var _card_list_vbox: VBoxContainer
var _rarity_buttons: Dictionary[int, Button] = {}

var _sword_inf_label: Label
var _aura_inf_label: Label
var _proj_inf_label: Label
var _finisher_label: Label

var _relic_search_edit: LineEdit
var _relic_list_vbox: VBoxContainer
var _god_mode_btn: Button


func _ready() -> void:
	layer = 110
	process_mode = Node.PROCESS_MODE_ALWAYS
	if card_pool == null:
		card_pool = CardPool.create_default()
	_all_cards = card_pool.get_all_cards()
	_all_cards.sort_custom(func(a: CardData, b: CardData) -> bool:
		if a.rarity != b.rarity:
			return a.rarity < b.rarity
		return a.title.naturalnocasecmp_to(b.title) < 0
	)
	_all_relics = RelicLoadoutComponent.load_all_default_relics()
	_build_ui()
	_root.visible = false
	_rebuild_card_list()
	_rebuild_relic_list()


func bind_level(spawner: LevelSpawner) -> void:
	level_spawner = spawner
	if spawner and spawner.card_draft and spawner.card_draft.card_pool:
		card_pool = spawner.card_draft.card_pool
		_all_cards = card_pool.get_all_cards()
		_all_cards.sort_custom(func(a: CardData, b: CardData) -> bool:
			if a.rarity != b.rarity:
				return a.rarity < b.rarity
			return a.title.naturalnocasecmp_to(b.title) < 0
		)
		if is_inside_tree():
			_rebuild_card_list()


func is_menu_open() -> bool:
	return _is_open


func toggle_menu() -> void:
	set_open(not _is_open)


func set_open(open_state: bool) -> void:
	if _is_open == open_state:
		return
	_is_open = open_state
	if _is_open:
		_saved_paused = get_tree().paused
		_saved_time_scale = Engine.time_scale
		_saved_mouse_mode = Input.mouse_mode
		Engine.time_scale = 1.0
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_root.visible = true
		refresh_state()
		if _card_search_edit and _tabs and _tabs.current_tab == 0:
			_card_search_edit.grab_focus()
		opened.emit()
	else:
		_root.visible = false
		var draft_open := level_spawner != null and is_instance_valid(level_spawner.card_draft) and level_spawner.card_draft.is_draft_open()
		var pause_open := level_spawner != null and is_instance_valid(level_spawner.pause_menu) and level_spawner.pause_menu._backdrop.visible
		if draft_open or pause_open:
			get_tree().paused = true
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			get_tree().paused = _saved_paused
			Engine.time_scale = _saved_time_scale
			Input.mouse_mode = _saved_mouse_mode
		closed.emit()


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			if key_ev.physical_keycode == KEY_QUOTELEFT or key_ev.keycode == KEY_ASCIITILDE or key_ev.unicode == 126 or key_ev.unicode == 96:
				toggle_menu()
				get_viewport().set_input_as_handled()
				return
			if _is_open and key_ev.physical_keycode == KEY_ESCAPE:
				set_open(false)
				get_viewport().set_input_as_handled()
				return


func _physics_process(_delta: float) -> void:
	if god_mode:
		var p := _get_player()
		if p != null:
			if p.hurtbox:
				p.hurtbox.invulnerable = true
			if p.health and p.health.current_health < p.health.max_health:
				p.health.current_health = p.health.max_health


## Programmatic search helper (also used by automated tests).
func set_card_search(query: String, rarity_filter: int = RARITY_ALL) -> void:
	_card_search_text = query
	_card_rarity_filter = rarity_filter
	if _card_search_edit and _card_search_edit.text != query:
		_card_search_edit.text = query
	_update_rarity_button_styles()
	_rebuild_card_list()


func get_visible_cards() -> Array[CardData]:
	var q := _card_search_text.strip_edges().to_lower()
	var out: Array[CardData] = []
	for card in _all_cards:
		if card == null:
			continue
		if _card_rarity_filter != RARITY_ALL and card.rarity != _card_rarity_filter:
			continue
		if not q.is_empty() and not _card_matches_query(card, q):
			continue
		out.append(card)
	return out


func grant_card(card: CardData, count: int = 1) -> bool:
	var p := _get_player()
	if p == null or p.cards == null or card == null:
		return false
	for _i in maxi(count, 1):
		p.cards.add_card(card)
	var stacks := p.cards.get_card_stacks(card)
	_set_status("Granted %s (now x%d)" % [card.title, stacks])
	refresh_state()
	return true


func add_element_to_ability(ability_id: StringName, element: StringName) -> Dictionary:
	var p := _get_player()
	if p == null or p.cards == null:
		return {}
	# Ensure Aux weapon is unlocked if infusing an Aux ability
	if ability_id != &"sword" and not p.cards.has_passive(ability_id):
		p.cards.passive_levels[ability_id] = 1
		p.cards.recalculate_stats(false)
	var info := p.cards.add_ability_infusion(ability_id, element)
	if ability_id == &"sword":
		p.cards.weapon_infusion = element
		var derived := ComboFinisherRegistry.get_finisher_for_element(element)
		if not derived.is_empty():
			p.cards.combo_finisher_id = derived
		p.cards.stats_updated.emit()
	_set_status("Infused %s with %s -> %s" % [String(ability_id).capitalize(), String(element).capitalize(), String(info.get("name", ""))])
	refresh_state()
	return info


func clear_ability_infusions(ability_id: StringName) -> void:
	var p := _get_player()
	if p == null or p.cards == null:
		return
	p.cards.ability_infusions.erase(ability_id)
	if ability_id == &"sword":
		p.cards.weapon_infusion = &""
		p.cards.combo_finisher_id = &""
	p.cards.stats_updated.emit()
	_set_status("Cleared infusions on %s" % String(ability_id).capitalize())
	refresh_state()


func equip_aux_weapon(passive_id: StringName) -> void:
	var p := _get_player()
	if p == null or p.cards == null:
		return
	var cat := PassiveLoadoutComponent.get_category(passive_id)
	# Replace existing passive in the same category so devs can test freely
	if cat != &"misc":
		var to_remove: Array[StringName] = []
		for existing: StringName in p.cards.passive_levels:
			if existing != passive_id and PassiveLoadoutComponent.get_category(existing) == cat:
				to_remove.append(existing)
		for rem in to_remove:
			p.cards.passive_levels.erase(rem)
	p.cards.passive_levels[passive_id] = int(p.cards.passive_levels.get(passive_id, 0)) + 1
	p.cards.recalculate_stats(false)
	_set_status("Equipped %s (Lv%d)" % [String(passive_id).replace("_", " ").capitalize(), int(p.cards.passive_levels[passive_id])])
	refresh_state()


func set_combo3_finisher(finisher_id: StringName) -> void:
	var p := _get_player()
	if p == null or p.cards == null:
		return
	p.cards.combo_finisher_id = finisher_id
	if not finisher_id.is_empty():
		p.cards.unlocked_finishers[finisher_id] = maxi(1, int(p.cards.unlocked_finishers.get(finisher_id, 0)))
	else:
		p.cards.weapon_infusion = &""
	p.cards.stats_updated.emit()
	_set_status("Combo 3 Finisher set to %s" % ComboFinisherRegistry.get_display_name(finisher_id))
	refresh_state()


func grant_relic(relic: RelicData) -> bool:
	var p := _get_player()
	if p == null or p.relics == null or relic == null:
		return false
	p.relics.add_relic(relic)
	_set_status("Added Relic: %s" % relic.title)
	refresh_state()
	return true


func trigger_floor_powerup(powerup_id: StringName, spawn_in_world: bool = false) -> void:
	var p := _get_player()
	if p == null:
		return
	if spawn_in_world:
		var parent := get_tree().current_scene if get_tree().current_scene else get_tree().root
		FloorPowerup3D.spawn(parent, p.global_position + p.facing_dir * 2.5, powerup_id)
		_set_status("Spawned %s orb in front of player" % FloorPowerup3D.get_display_name(powerup_id))
	elif p.powerups:
		p.powerups.activate_powerup(powerup_id)
		_set_status("Activated %s" % FloorPowerup3D.get_display_name(powerup_id))
	refresh_state()


func refresh_state() -> void:
	_rebuild_card_list()
	_refresh_elements_tab()
	_rebuild_relic_list()
	if _god_mode_btn:
		_god_mode_btn.text = "God Mode: ON" if god_mode else "God Mode: OFF"


func _get_player() -> Player3D:
	if is_instance_valid(level_spawner) and is_instance_valid(level_spawner.player):
		return level_spawner.player
	if is_inside_tree():
		return get_tree().get_first_node_in_group(&"player") as Player3D
	return null


func _set_status(msg: String) -> void:
	if _status_label:
		_status_label.text = msg


func _card_matches_query(card: CardData, q: String) -> bool:
	if card.title.to_lower().contains(q):
		return true
	if String(card.id).to_lower().contains(q):
		return true
	if card.get_rarity_name().to_lower().contains(q):
		return true
	if card.flavor_text.to_lower().contains(q):
		return true
	if String(card.infusion_element).to_lower().contains(q):
		return true
	if String(card.passive_grant_id).to_lower().contains(q):
		return true
	if String(card.required_element).to_lower().contains(q):
		return true
	if String(card.trigger_effect_id).to_lower().contains(q):
		return true
	for line in card.get_stat_lines():
		if line.to_lower().contains(q):
			return true
	return false


func _rebuild_card_list() -> void:
	if _card_list_vbox == null:
		return
	for child in _card_list_vbox.get_children():
		child.queue_free()

	var p := _get_player()
	var visible_cards := get_visible_cards()
	if _card_count_label:
		_card_count_label.text = "Showing %d / %d cards" % [visible_cards.size(), _all_cards.size()]

	for card in visible_cards:
		_card_list_vbox.add_child(_make_card_row(card, p))


func _make_card_row(card: CardData, p: Player3D) -> PanelContainer:
	var row_panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.10, 0.14, 0.94)
	style.border_color = card.get_border_color()
	style.border_width_left = 4
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.set_corner_radius_all(6)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	row_panel.add_theme_stylebox_override(&"panel", style)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override(&"separation", 10)
	row_panel.add_child(hbox)

	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.add_theme_constant_override(&"separation", 2)
	hbox.add_child(info_vbox)

	var stacks := p.cards.get_card_stacks(card) if (p != null and p.cards != null) else 0
	var stack_suffix := "  [x%d]" % stacks if stacks > 0 else ""
	var title_lbl := Label.new()
	title_lbl.text = "%s  (%s)%s" % [card.title, card.get_rarity_name(), stack_suffix]
	title_lbl.add_theme_font_size_override(&"font_size", 14)
	title_lbl.add_theme_color_override(&"font_color", card.get_border_color().lightened(0.28))
	info_vbox.add_child(title_lbl)

	var lines := card.get_stat_lines()
	var summary := "  •  ".join(lines) if not lines.is_empty() else card.flavor_text
	var desc_lbl := Label.new()
	desc_lbl.text = summary
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.add_theme_font_size_override(&"font_size", 12)
	desc_lbl.add_theme_color_override(&"font_color", Color(0.84, 0.86, 0.92, 0.9))
	info_vbox.add_child(desc_lbl)

	var add_btn := Button.new()
	add_btn.text = "+1"
	add_btn.custom_minimum_size = Vector2(46, 30)
	add_btn.pressed.connect(func() -> void: grant_card(card, 1))
	hbox.add_child(add_btn)

	var add3_btn := Button.new()
	add3_btn.text = "+3"
	add3_btn.custom_minimum_size = Vector2(46, 30)
	add3_btn.pressed.connect(func() -> void: grant_card(card, 3))
	hbox.add_child(add3_btn)

	return row_panel


func _refresh_elements_tab() -> void:
	var p := _get_player()
	if p == null or p.cards == null:
		return
	if _sword_inf_label:
		_sword_inf_label.text = _format_ability_infusion(p, &"sword", "Sword")
	if _aura_inf_label:
		var aura_id := p.passives.get_passive_in_category(&"aura") if p.passives else &""
		if aura_id.is_empty():
			_aura_inf_label.text = "Aura Slot: Empty (Click +Element or Equip Burn Aura)"
		else:
			var lvl := p.passives.get_passive_level(aura_id)
			_aura_inf_label.text = _format_ability_infusion(p, aura_id, "%s Lv%d" % [String(aura_id).replace("_", " ").capitalize(), lvl])
	if _proj_inf_label:
		var proj_id := p.passives.get_passive_in_category(&"projectile") if p.passives else &""
		if proj_id.is_empty():
			_proj_inf_label.text = "Projectile Slot: Empty (Equip Frost Orbit or Blade Volley)"
		else:
			var lvl := p.passives.get_passive_level(proj_id)
			_proj_inf_label.text = _format_ability_infusion(p, proj_id, "%s Lv%d" % [String(proj_id).replace("_", " ").capitalize(), lvl])
	if _finisher_label:
		var fin_id := p.cards.get_effective_combo_finisher_id()
		var primed := "  [NEXT HIT PRIMED!]" if p.next_attack_is_finisher else ""
		_finisher_label.text = "Active Combo 3 Finisher: %s%s" % [ComboFinisherRegistry.get_display_name(fin_id), primed]


func _format_ability_infusion(p: Player3D, ability_id: StringName, display: String) -> String:
	var elems := p.cards.get_ability_infusions(ability_id)
	var info := InfusionRegistry.resolve(elems)
	var elem_names: Array[String] = []
	for e in elems:
		elem_names.append(String(e).capitalize())
	var raw_str := " + ".join(elem_names) if not elem_names.is_empty() else "None"
	return "%s  —  %s  [%s]" % [display, String(info["name"]), raw_str]


func _rebuild_relic_list() -> void:
	if _relic_list_vbox == null:
		return
	for child in _relic_list_vbox.get_children():
		child.queue_free()

	var p := _get_player()
	var q := _relic_search_text.strip_edges().to_lower()
	for relic in _all_relics:
		if relic == null:
			continue
		if not q.is_empty():
			var hit := relic.title.to_lower().contains(q) or relic.description.to_lower().contains(q) or String(relic.id).to_lower().contains(q)
			if not hit:
				continue
		var panel := PanelContainer.new()
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.10, 0.10, 0.14, 0.94)
		style.border_color = relic.accent_color
		style.border_width_left = 4
		style.border_width_top = 1
		style.border_width_right = 1
		style.border_width_bottom = 1
		style.set_corner_radius_all(6)
		style.content_margin_left = 10
		style.content_margin_right = 10
		style.content_margin_top = 6
		style.content_margin_bottom = 6
		panel.add_theme_stylebox_override(&"panel", style)

		var hbox := HBoxContainer.new()
		panel.add_child(hbox)

		var vbox := VBoxContainer.new()
		vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hbox.add_child(vbox)

		var stacks := int(p.relics.relic_stacks.get(relic.id, 0)) if (p and p.relics) else 0
		var title := Label.new()
		title.text = "%s%s" % [relic.title, ("  [x%d]" % stacks if stacks > 0 else "")]
		title.add_theme_font_size_override(&"font_size", 14)
		title.add_theme_color_override(&"font_color", relic.accent_color.lightened(0.2))
		vbox.add_child(title)

		var desc := Label.new()
		desc.text = relic.description
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override(&"font_size", 12)
		desc.add_theme_color_override(&"font_color", Color(0.84, 0.86, 0.92, 0.9))
		vbox.add_child(desc)

		var btn := Button.new()
		btn.text = "+ Add"
		btn.custom_minimum_size = Vector2(68, 30)
		btn.pressed.connect(func() -> void: grant_relic(relic))
		hbox.add_child(btn)

		_relic_list_vbox.add_child(panel)


func _update_rarity_button_styles() -> void:
	for key: int in _rarity_buttons:
		var btn: Button = _rarity_buttons[key]
		btn.modulate = Color(1.15, 1.05, 0.72, 1.0) if key == _card_rarity_filter else Color(0.82, 0.84, 0.90, 0.9)


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "DevMenuRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.02, 0.05, 0.72)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(860, 580)
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color(0.07, 0.07, 0.11, 0.97)
	pstyle.border_color = Color(0.42, 0.82, 0.98, 0.88)
	pstyle.set_border_width_all(2)
	pstyle.set_corner_radius_all(10)
	pstyle.content_margin_left = 18
	pstyle.content_margin_right = 18
	pstyle.content_margin_top = 14
	pstyle.content_margin_bottom = 14
	panel.add_theme_stylebox_override(&"panel", pstyle)
	center.add_child(panel)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override(&"separation", 10)
	panel.add_child(main_vbox)

	# Header bar
	var header := HBoxContainer.new()
	main_vbox.add_child(header)

	var title := Label.new()
	title.text = "DEVELOPER DEBUG MENU   [~]"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override(&"font_size", 20)
	title.add_theme_color_override(&"font_color", Color(0.55, 0.90, 1.0))
	header.add_child(title)

	var close_btn := Button.new()
	close_btn.text = "Close [Esc]"
	close_btn.pressed.connect(func() -> void: set_open(false))
	header.add_child(close_btn)

	# Tabs
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vbox.add_child(_tabs)

	_build_cards_tab(_tabs)
	_build_elements_tab(_tabs)
	_build_relics_powerups_tab(_tabs)
	_build_combat_world_tab(_tabs)

	# Status footer
	_status_label = Label.new()
	_status_label.text = "Ready — type to search any card or pick elements directly."
	_status_label.add_theme_font_size_override(&"font_size", 12)
	_status_label.add_theme_color_override(&"font_color", Color(0.78, 0.92, 0.72, 0.92))
	main_vbox.add_child(_status_label)


func _build_cards_tab(parent: TabContainer) -> void:
	var tab := VBoxContainer.new()
	tab.name = "Cards"
	tab.add_theme_constant_override(&"separation", 8)
	parent.add_child(tab)

	# Search + quick XP/Draft row
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override(&"separation", 8)
	tab.add_child(top_row)

	_card_search_edit = LineEdit.new()
	_card_search_edit.placeholder_text = "Search cards by name, element, stat, tag, or flavor..."
	_card_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_search_edit.clear_button_enabled = true
	_card_search_edit.text_changed.connect(func(new_text: String) -> void:
		_card_search_text = new_text
		_rebuild_card_list())
	top_row.add_child(_card_search_edit)

	var draft_btn := Button.new()
	draft_btn.text = "Open Draft"
	draft_btn.pressed.connect(func() -> void:
		var p := _get_player()
		if is_instance_valid(level_spawner) and is_instance_valid(level_spawner.card_draft):
			set_open(false)
			var lvl := p.experience.level if (p and p.experience) else 2
			level_spawner.card_draft.queue_level_up(lvl))
	top_row.add_child(draft_btn)

	var lvl_btn := Button.new()
	lvl_btn.text = "+1 Level"
	lvl_btn.pressed.connect(func() -> void:
		var p := _get_player()
		if p and p.experience:
			var need := maxf(p.experience.xp_to_next - p.experience.current_xp, 1.0)
			p.experience.add_xp(need / maxf(p.experience.xp_gain_multiplier, 0.01))
			_set_status("Leveled up to Lv%d" % p.experience.level)
			refresh_state())
	top_row.add_child(lvl_btn)

	# Rarity filter row
	var filter_row := HBoxContainer.new()
	filter_row.add_theme_constant_override(&"separation", 6)
	tab.add_child(filter_row)

	var filters := [
		[RARITY_ALL, "All"],
		[CardData.Rarity.NORMAL, "Normal"],
		[CardData.Rarity.ADVANCED, "Advanced"],
		[CardData.Rarity.LEGENDARY, "Legendary"],
		[CardData.Rarity.RED, "Red"],
	]
	for pair in filters:
		var r_val: int = pair[0]
		var r_lbl: String = pair[1]
		var btn := Button.new()
		btn.text = r_lbl
		btn.pressed.connect(func() -> void:
			_card_rarity_filter = r_val
			_update_rarity_button_styles()
			_rebuild_card_list())
		filter_row.add_child(btn)
		_rarity_buttons[r_val] = btn
	_update_rarity_button_styles()

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filter_row.add_child(spacer)

	_card_count_label = Label.new()
	_card_count_label.add_theme_font_size_override(&"font_size", 12)
	_card_count_label.add_theme_color_override(&"font_color", Color(0.75, 0.80, 0.88))
	filter_row.add_child(_card_count_label)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab.add_child(scroll)

	_card_list_vbox = VBoxContainer.new()
	_card_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_list_vbox.add_theme_constant_override(&"separation", 6)
	scroll.add_child(_card_list_vbox)


func _build_elements_tab(parent: TabContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Elements & Infusions"
	parent.add_child(scroll)

	var tab := VBoxContainer.new()
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab.add_theme_constant_override(&"separation", 12)
	scroll.add_child(tab)

	# Sword Infusion section
	_sword_inf_label = _add_section_header(tab, "Sword — Uninfused")
	_add_element_buttons_row(tab, func(el: StringName) -> void: add_element_to_ability(&"sword", el), func() -> void: clear_ability_infusions(&"sword"))

	tab.add_child(HSeparator.new())

	# Aura Slot Infusion section
	_aura_inf_label = _add_section_header(tab, "Aura Slot — Empty")
	var aura_equip_row := HBoxContainer.new()
	aura_equip_row.add_theme_constant_override(&"separation", 8)
	tab.add_child(aura_equip_row)
	var eq_burn := Button.new()
	eq_burn.text = "Equip / Lv+1 Burn Aura"
	eq_burn.pressed.connect(func() -> void: equip_aux_weapon(&"burn_aura"))
	aura_equip_row.add_child(eq_burn)
	var aura_draft_btn := Button.new()
	aura_draft_btn.text = "Open Aura Infusion Draft"
	aura_draft_btn.pressed.connect(func() -> void:
		if is_instance_valid(level_spawner) and is_instance_valid(level_spawner.card_draft):
			set_open(false)
			level_spawner.card_draft.queue_infusion_draft(&"burn_aura", 1))
	aura_equip_row.add_child(aura_draft_btn)
	_add_element_buttons_row(tab, func(el: StringName) -> void: add_element_to_ability(&"burn_aura", el), func() -> void: clear_ability_infusions(&"burn_aura"))

	tab.add_child(HSeparator.new())

	# Projectile Slot Infusion section
	_proj_inf_label = _add_section_header(tab, "Projectile Slot — Empty")
	var proj_equip_row := HBoxContainer.new()
	proj_equip_row.add_theme_constant_override(&"separation", 8)
	tab.add_child(proj_equip_row)
	var eq_orbit := Button.new()
	eq_orbit.text = "Equip / Lv+1 Frost Orbit"
	eq_orbit.pressed.connect(func() -> void: equip_aux_weapon(&"frost_orbit"))
	proj_equip_row.add_child(eq_orbit)
	var eq_volley := Button.new()
	eq_volley.text = "Equip / Lv+1 Blade Volley"
	eq_volley.pressed.connect(func() -> void: equip_aux_weapon(&"arcane_volley"))
	proj_equip_row.add_child(eq_volley)
	_add_element_buttons_row(tab, func(el: StringName) -> void:
		var p := _get_player()
		var pid: StringName = p.passives.get_passive_in_category(&"projectile") if (p and p.passives) else &""
		if pid.is_empty():
			pid = &"arcane_volley"
			equip_aux_weapon(pid)
		add_element_to_ability(pid, el)
	, func() -> void:
		var p := _get_player()
		var pid: StringName = p.passives.get_passive_in_category(&"projectile") if (p and p.passives) else &"arcane_volley"
		clear_ability_infusions(pid))

	tab.add_child(HSeparator.new())

	# Combo 3 Finisher override section
	_finisher_label = _add_section_header(tab, "Active Combo 3 Finisher: Physical Cleave")
	var fin_row := HBoxContainer.new()
	fin_row.add_theme_constant_override(&"separation", 8)
	tab.add_child(fin_row)
	for pair in [
		[&"", "Physical Cleave"],
		[&"lightning_strike", "Lightning Strike"],
		[&"frost_nova", "Frost Nova"],
		[&"flame_slam", "Flame Slam"],
		[&"venom_rend", "Venom Rend"],
	]:
		var fid: StringName = pair[0]
		var flbl: String = pair[1]
		var fbtn := Button.new()
		fbtn.text = flbl
		fbtn.pressed.connect(func() -> void: set_combo3_finisher(fid))
		fin_row.add_child(fbtn)

	var prime_btn := Button.new()
	prime_btn.text = "Prime Next Attack as Combo 3 Finisher"
	prime_btn.pressed.connect(func() -> void:
		var p := _get_player()
		if p:
			p.next_attack_is_finisher = true
			_set_status("Next melee attack will immediately fire Combo 3 Finisher!")
			refresh_state())
	tab.add_child(prime_btn)


func _build_relics_powerups_tab(parent: TabContainer) -> void:
	var tab := VBoxContainer.new()
	tab.name = "Relics & Powerups"
	tab.add_theme_constant_override(&"separation", 10)
	parent.add_child(tab)

	# Temporary Floor Powerups
	_add_section_header(tab, "Temporary Floor Powerups")
	var p_grid := GridContainer.new()
	p_grid.columns = 4
	p_grid.add_theme_constant_override(&"h_separation", 8)
	p_grid.add_theme_constant_override(&"v_separation", 6)
	tab.add_child(p_grid)

	for kind in FloorPowerup3D.ALL_POWERUPS:
		var act_btn := Button.new()
		act_btn.text = "Activate: %s" % FloorPowerup3D.get_display_name(kind)
		act_btn.modulate = FloorPowerup3D.get_color(kind).lightened(0.25)
		act_btn.pressed.connect(func() -> void: trigger_floor_powerup(kind, false))
		p_grid.add_child(act_btn)

	for kind in FloorPowerup3D.ALL_POWERUPS:
		var sp_btn := Button.new()
		sp_btn.text = "Spawn Orb: %s" % FloorPowerup3D.get_display_name(kind)
		sp_btn.pressed.connect(func() -> void: trigger_floor_powerup(kind, true))
		p_grid.add_child(sp_btn)

	tab.add_child(HSeparator.new())

	# Dungeon Relics
	var r_top := HBoxContainer.new()
	r_top.add_theme_constant_override(&"separation", 8)
	tab.add_child(r_top)

	_relic_search_edit = LineEdit.new()
	_relic_search_edit.placeholder_text = "Search Relics..."
	_relic_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_relic_search_edit.clear_button_enabled = true
	_relic_search_edit.text_changed.connect(func(txt: String) -> void:
		_relic_search_text = txt
		_rebuild_relic_list())
	r_top.add_child(_relic_search_edit)

	var r_draft := Button.new()
	r_draft.text = "Open Relic Draft"
	r_draft.pressed.connect(func() -> void:
		if is_instance_valid(level_spawner) and is_instance_valid(level_spawner.card_draft):
			set_open(false)
			level_spawner.card_draft.queue_relic_draft(RelicLoadoutComponent.roll_relic_offer(3)))
	r_top.add_child(r_draft)

	var r_spawn := Button.new()
	r_spawn.text = "Spawn Relic Shrine"
	r_spawn.pressed.connect(func() -> void:
		var p := _get_player()
		if p and is_instance_valid(level_spawner):
			var shrine := RelicShrine3D.spawn(level_spawner, p.global_position + p.facing_dir * 3.0)
			if shrine:
				shrine.opened.connect(level_spawner._on_relic_shrine_opened)
				_set_status("Spawned Relic Shrine in front of player"))
	r_top.add_child(r_spawn)

	var r_scroll := ScrollContainer.new()
	r_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tab.add_child(r_scroll)

	_relic_list_vbox = VBoxContainer.new()
	_relic_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_relic_list_vbox.add_theme_constant_override(&"separation", 6)
	r_scroll.add_child(_relic_list_vbox)


func _build_combat_world_tab(parent: TabContainer) -> void:
	var tab := VBoxContainer.new()
	tab.name = "Combat & World"
	tab.add_theme_constant_override(&"separation", 12)
	parent.add_child(tab)

	_add_section_header(tab, "Player Controls")
	var p_row := HBoxContainer.new()
	p_row.add_theme_constant_override(&"separation", 8)
	tab.add_child(p_row)

	var heal_btn := Button.new()
	heal_btn.text = "Full Heal & MP"
	heal_btn.pressed.connect(func() -> void:
		var p := _get_player()
		if p:
			if p.health: p.health.reset()
			if p.mana: p.mana.reset()
			_set_status("Restored full HP & MP"))
	p_row.add_child(heal_btn)

	_god_mode_btn = Button.new()
	_god_mode_btn.text = "God Mode: OFF"
	_god_mode_btn.pressed.connect(func() -> void:
		god_mode = not god_mode
		var p := _get_player()
		if p and p.hurtbox and not god_mode:
			p.hurtbox.invulnerable = false
		_set_status("God Mode: %s" % ("ON" if god_mode else "OFF"))
		refresh_state())
	p_row.add_child(_god_mode_btn)

	var bt_btn := Button.new()
	bt_btn.text = "Trigger Bullet Time"
	bt_btn.pressed.connect(func() -> void:
		var fb := HitFeedbackService.get_service(self)
		var p := _get_player()
		if fb and p and p.defense:
			set_open(false)
			fb.start_bullet_time(p.defense.get_effective_bullet_time_duration(), p.defense.bullet_time_enemy_scale, p.defense.bullet_time_player_scale))
	p_row.add_child(bt_btn)

	var swap_btn := Button.new()
	swap_btn.text = "Swap Character (F/M)"
	swap_btn.pressed.connect(func() -> void:
		if is_instance_valid(level_spawner):
			level_spawner.swap_player_character()
			_set_status("Swapped character variant")
			refresh_state())
	p_row.add_child(swap_btn)

	tab.add_child(HSeparator.new())

	_add_section_header(tab, "Enemies, Waves & Drops")
	var e_row := HBoxContainer.new()
	e_row.add_theme_constant_override(&"separation", 8)
	tab.add_child(e_row)

	var sp_z := Button.new()
	sp_z.text = "Spawn 3 Zombies"
	sp_z.pressed.connect(func() -> void:
		if is_instance_valid(level_spawner) and is_instance_valid(level_spawner.enemy_spawner):
			level_spawner.enemy_spawner.spawn_batch(3)
			_set_status("Telegraphed 3 enemies"))
	e_row.add_child(sp_z)

	var sp_boss := Button.new()
	sp_boss.text = "Spawn Boss"
	sp_boss.pressed.connect(func() -> void:
		if is_instance_valid(level_spawner) and is_instance_valid(level_spawner.enemy_spawner):
			level_spawner.enemy_spawner.spawn_boss()
			_set_status("Spawned Boss Monster!"))
	e_row.add_child(sp_boss)

	var wave_btn := Button.new()
	wave_btn.text = "Advance Wave (+1)"
	wave_btn.pressed.connect(func() -> void:
		if is_instance_valid(level_spawner) and is_instance_valid(level_spawner.enemy_spawner):
			level_spawner.enemy_spawner.current_wave += 1
			level_spawner.enemy_spawner.wave_changed.emit(level_spawner.enemy_spawner.current_wave)
			_set_status("Advanced to Wave %d" % level_spawner.enemy_spawner.current_wave))
	e_row.add_child(wave_btn)

	var kill_btn := Button.new()
	kill_btn.text = "Kill All Enemies"
	kill_btn.pressed.connect(func() -> void:
		var count := 0
		for node in get_tree().get_nodes_in_group(&"enemies"):
			var hc := node.get_node_or_null(^"HealthComponent") as HealthComponent
			if hc and not hc.is_dead():
				hc.take_damage(9999999.0, null)
				count += 1
		_set_status("Eliminated %d enemies" % count))
	e_row.add_child(kill_btn)

	var xp_btn := Button.new()
	xp_btn.text = "Drop 250 XP Burst"
	xp_btn.pressed.connect(func() -> void:
		var p := _get_player()
		if p:
			var fx_p := get_tree().current_scene if get_tree().current_scene else get_tree().root
			XpPickup3D.spawn_drop_burst(fx_p, p.global_position + p.facing_dir * 2.0, 250.0, p.global_position.y)
			_set_status("Dropped 250 XP burst in front of player"))
	e_row.add_child(xp_btn)


func _add_section_header(parent: Node, text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override(&"font_size", 15)
	lbl.add_theme_color_override(&"font_color", Color(1.0, 0.90, 0.62))
	parent.add_child(lbl)
	return lbl


func _add_element_buttons_row(parent: Node, on_pick: Callable, on_clear: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	parent.add_child(row)
	for el in InfusionRegistry.ALL_ELEMENTS:
		var btn := Button.new()
		btn.text = "+ %s" % String(el).capitalize()
		btn.modulate = InfusionRegistry.get_element_color(el).lightened(0.2)
		btn.custom_minimum_size = Vector2(110, 32)
		btn.pressed.connect(func() -> void: on_pick.call(el))
		row.add_child(btn)
	var clr := Button.new()
	clr.text = "Clear"
	clr.custom_minimum_size = Vector2(72, 32)
	clr.pressed.connect(on_clear)
	row.add_child(clr)
