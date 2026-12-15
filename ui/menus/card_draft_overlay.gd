class_name CardDraftOverlay
extends CanvasLayer

## Level-up card draft UI.
## Pauses the game when the player levels up, rolls up to `offer_count` (3)
## distinct cards with rarity gradient accents, and applies the player's pick(s).
##
## Rarity gradient accents:
##   - Normal:    Grey -> Blue
##   - Advanced:  Purple -> Black
##   - Legendary: Purple -> Gold
##   - Red:       Crimson -> Dark Blood (Game-Breaking section)

signal draft_opened(level: int, offered_cards: Array[CardData])
signal card_chosen(card: CardData)
signal draft_closed

@export var offer_count: int = 3
@export var picks_per_level: int = 1
@export var allow_red_cards: bool = true

const CARD_SIZE := Vector2(268, 378)

var card_pool: CardPool
var _player: Player3D
var _experience: ExperienceComponent
var _loadout: CardLoadoutComponent

var _pending_levels: Array[int] = []
var _current_offer: Array[CardData] = []
var _picked_indices: Dictionary[int, bool] = {}
var _picks_remaining: int = 0
var _is_open: bool = false
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE

var _root: Control
var _header_label: Label
var _subtitle_label: Label
var _cards_row: HBoxContainer
var _card_buttons: Array[Button] = []


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	if card_pool == null:
		card_pool = CardPool.create_default()
	_build_ui()
	_root.visible = false


func bind_player(target_player: Player3D) -> void:
	if _experience and _experience.leveled_up.is_connected(_on_player_leveled_up):
		_experience.leveled_up.disconnect(_on_player_leveled_up)

	_player = target_player
	_experience = target_player.experience if target_player else null
	_loadout = target_player.cards if target_player else null

	if _experience:
		_experience.leveled_up.connect(_on_player_leveled_up)


func is_draft_open() -> bool:
	return _is_open


## Opens a draft immediately for the given level (or queues it if one is already open).
func queue_level_up(new_level: int) -> void:
	_pending_levels.append(new_level)
	if not _is_open:
		_open_next_draft()


## Programmatic selection (also used by click & hotkeys 1/2/3 and tests).
func pick_card_at(index: int) -> bool:
	if not _is_open or index < 0 or index >= _current_offer.size():
		return false
	if _picked_indices.has(index):
		return false

	var card := _current_offer[index]
	_picked_indices[index] = true
	_picks_remaining -= 1

	if _loadout:
		_loadout.add_card(card)
	card_chosen.emit(card)

	if index < _card_buttons.size():
		var btn := _card_buttons[index]
		btn.disabled = true
		btn.modulate = Color(0.55, 0.55, 0.6, 0.7)

	if _picks_remaining <= 0 or _picked_indices.size() >= _current_offer.size():
		_finish_current_draft()
	else:
		_update_subtitle()
	return true


func _unhandled_input(event: InputEvent) -> void:
	if not _is_open:
		return
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			var idx := -1
			match key_ev.physical_keycode:
				KEY_1, KEY_KP_1:
					idx = 0
				KEY_2, KEY_KP_2:
					idx = 1
				KEY_3, KEY_KP_3:
					idx = 2
			if idx >= 0 and idx < _current_offer.size():
				get_viewport().set_input_as_handled()
				pick_card_at(idx)


func _on_player_leveled_up(new_level: int) -> void:
	queue_level_up(new_level)


func _open_next_draft() -> void:
	if _pending_levels.is_empty():
		return
	if card_pool == null:
		card_pool = CardPool.create_default()

	var lvl: int = _pending_levels.pop_front()
	var owned := _loadout.card_stacks if _loadout else {}
	var owned_passives := _loadout.passive_levels if _loadout else {}
	var max_slots := _player.passives.max_slots if (_player and _player.passives) else 2
	var guarantee_passive := (lvl == 2 and owned_passives.is_empty())
	_current_offer = card_pool.roll_draft(
		maxi(offer_count, 1),
		owned,
		allow_red_cards,
		owned_passives,
		max_slots,
		guarantee_passive
	)
	if _current_offer.is_empty():
		if not _pending_levels.is_empty():
			_open_next_draft()
		return

	_picked_indices.clear()
	_picks_remaining = clampi(picks_per_level, 1, _current_offer.size())
	if not _is_open:
		_saved_mouse_mode = Input.mouse_mode
	_is_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true

	_header_label.text = "LEVEL UP!  —  LEVEL %d" % lvl
	_update_subtitle()
	_populate_cards()
	_root.visible = true
	draft_opened.emit(lvl, _current_offer)


func _finish_current_draft() -> void:
	_is_open = false
	_current_offer.clear()
	_picked_indices.clear()
	_clear_card_buttons()

	if not _pending_levels.is_empty():
		_open_next_draft()
		return

	_root.visible = false
	get_tree().paused = false
	Input.mouse_mode = _saved_mouse_mode
	draft_closed.emit()


func _update_subtitle() -> void:
	var count := _current_offer.size()
	if _picks_remaining <= 1:
		_subtitle_label.text = "Pick a card (%d offered)  •  Click or press 1-%d" % [count, count]
	else:
		_subtitle_label.text = "Pick %d more cards  •  Click or press 1-%d" % [_picks_remaining, count]


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "DraftRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.03, 0.02, 0.06, 0.76)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 18)
	center.add_child(vbox)

	_header_label = Label.new()
	_header_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var header_settings := LabelSettings.new()
	header_settings.font_size = 34
	header_settings.font_color = Color(1.0, 0.94, 0.72, 1.0)
	header_settings.outline_size = 8
	header_settings.outline_color = Color(0.06, 0.03, 0.09, 0.95)
	_header_label.label_settings = header_settings
	vbox.add_child(_header_label)

	_subtitle_label = Label.new()
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sub_settings := LabelSettings.new()
	sub_settings.font_size = 15
	sub_settings.font_color = Color(0.84, 0.84, 0.90, 0.92)
	sub_settings.outline_size = 4
	sub_settings.outline_color = Color(0.04, 0.02, 0.06, 0.9)
	_subtitle_label.label_settings = sub_settings
	vbox.add_child(_subtitle_label)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	vbox.add_child(spacer)

	_cards_row = HBoxContainer.new()
	_cards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards_row.add_theme_constant_override("separation", 26)
	vbox.add_child(_cards_row)


func _clear_card_buttons() -> void:
	for btn in _card_buttons:
		if is_instance_valid(btn):
			btn.queue_free()
	_card_buttons.clear()


func _populate_cards() -> void:
	_clear_card_buttons()
	for i in _current_offer.size():
		var card := _current_offer[i]
		var btn := _create_card_button(card, i)
		_cards_row.add_child(btn)
		_card_buttons.append(btn)

		# Staggered entrance pop-in
		btn.scale = Vector2(0.86, 0.86)
		btn.modulate.a = 0.0
		var tween := create_tween()
		tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tween.tween_property(btn, ^"scale", Vector2.ONE, 0.22) \
			.set_delay(i * 0.06).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(btn, ^"modulate:a", 1.0, 0.16).set_delay(i * 0.06)


func _create_card_button(card: CardData, index: int) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = CARD_SIZE
	btn.pivot_offset = CARD_SIZE * 0.5
	btn.focus_mode = Control.FOCUS_NONE
	btn.clip_contents = true
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var border_col := card.get_border_color()
	var normal_style := _make_card_style(Color(0.08, 0.08, 0.11, 0.96), border_col, 2)
	var hover_style := _make_card_style(Color(0.11, 0.11, 0.16, 0.98), border_col.lightened(0.22), 3)
	var pressed_style := _make_card_style(Color(0.06, 0.06, 0.09, 0.98), border_col, 3)

	btn.add_theme_stylebox_override("normal", normal_style)
	btn.add_theme_stylebox_override("hover", hover_style)
	btn.add_theme_stylebox_override("pressed", pressed_style)
	btn.add_theme_stylebox_override("disabled", normal_style)

	# Full-card subtle rarity gradient wash
	var grad_colors := card.get_gradient_colors()
	var wash := TextureRect.new()
	wash.set_anchors_preset(Control.PRESET_FULL_RECT)
	wash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wash.stretch_mode = TextureRect.STRETCH_SCALE
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wash.modulate = Color(1.0, 1.0, 1.0, 0.24)
	wash.texture = _make_gradient_texture(grad_colors[0], grad_colors[1], Vector2(0.0, 0.0), Vector2(1.0, 1.0))
	btn.add_child(wash)

	# Outer layout inside card
	var layout := VBoxContainer.new()
	layout.set_anchors_preset(Control.PRESET_FULL_RECT)
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_theme_constant_override("separation", 0)
	btn.add_child(layout)

	# Top rarity gradient accent banner
	var banner := PanelContainer.new()
	banner.custom_minimum_size = Vector2(0, 74)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var banner_empty := StyleBoxEmpty.new()
	banner.add_theme_stylebox_override("panel", banner_empty)
	layout.add_child(banner)

	var banner_grad := TextureRect.new()
	banner_grad.set_anchors_preset(Control.PRESET_FULL_RECT)
	banner_grad.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	banner_grad.stretch_mode = TextureRect.STRETCH_SCALE
	banner_grad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_grad.texture = _make_gradient_texture(grad_colors[0], grad_colors[1], Vector2(0.0, 0.0), Vector2(1.0, 0.85))
	banner.add_child(banner_grad)

	var banner_margin := MarginContainer.new()
	banner_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_margin.add_theme_constant_override("margin_left", 14)
	banner_margin.add_theme_constant_override("margin_right", 14)
	banner_margin.add_theme_constant_override("margin_top", 10)
	banner_margin.add_theme_constant_override("margin_bottom", 8)
	banner.add_child(banner_margin)

	var banner_vbox := VBoxContainer.new()
	banner_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_vbox.add_theme_constant_override("separation", 4)
	banner_margin.add_child(banner_vbox)

	# Top row: Rarity badge + owned stack count
	var badge_row := HBoxContainer.new()
	badge_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_vbox.add_child(badge_row)

	var rarity_lbl := Label.new()
	rarity_lbl.text = card.get_rarity_name()
	rarity_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rarity_settings := LabelSettings.new()
	rarity_settings.font_size = 11
	rarity_settings.font_color = Color(1.0, 1.0, 1.0, 0.94)
	rarity_settings.outline_size = 3
	rarity_settings.outline_color = Color(0.04, 0.02, 0.06, 0.95)
	rarity_lbl.label_settings = rarity_settings
	badge_row.add_child(rarity_lbl)

	var owned_stacks := _loadout.get_card_stacks(card) if _loadout else 0
	if owned_stacks > 0:
		var stack_lbl := Label.new()
		stack_lbl.text = "x%d" % owned_stacks
		var stack_settings := LabelSettings.new()
		stack_settings.font_size = 12
		stack_settings.font_color = Color(1.0, 0.92, 0.55, 1.0)
		stack_settings.outline_size = 3
		stack_settings.outline_color = Color(0.04, 0.02, 0.06, 0.95)
		stack_lbl.label_settings = stack_settings
		badge_row.add_child(stack_lbl)

	# Card Title
	var title_lbl := Label.new()
	title_lbl.text = card.title
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var title_settings := LabelSettings.new()
	title_settings.font_size = 21
	title_settings.font_color = Color(1.0, 1.0, 1.0, 1.0)
	title_settings.outline_size = 5
	title_settings.outline_color = Color(0.04, 0.02, 0.06, 0.95)
	title_lbl.label_settings = title_settings
	banner_vbox.add_child(title_lbl)

	# Body content
	var body_margin := MarginContainer.new()
	body_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_margin.add_theme_constant_override("margin_left", 16)
	body_margin.add_theme_constant_override("margin_right", 16)
	body_margin.add_theme_constant_override("margin_top", 14)
	body_margin.add_theme_constant_override("margin_bottom", 12)
	layout.add_child(body_margin)

	var body_vbox := VBoxContainer.new()
	body_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_vbox.add_theme_constant_override("separation", 8)
	body_margin.add_child(body_vbox)

	# Stat lines
	var stat_lines := card.get_stat_lines()
	for line in stat_lines:
		var stat_lbl := Label.new()
		stat_lbl.text = "•  " + line
		stat_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var stat_settings := LabelSettings.new()
		stat_settings.font_size = 14
		if card.rarity == CardData.Rarity.RED and line.begins_with("GAME-BREAKER"):
			stat_settings.font_color = Color(1.0, 0.42, 0.46, 1.0)
		else:
			stat_settings.font_color = Color(0.95, 0.96, 0.99, 0.96)
		stat_settings.outline_size = 2
		stat_settings.outline_color = Color(0.03, 0.02, 0.05, 0.9)
		stat_lbl.label_settings = stat_settings
		body_vbox.add_child(stat_lbl)

	var flex_spacer := Control.new()
	flex_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	flex_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_vbox.add_child(flex_spacer)

	# Meme flavor text
	if not card.flavor_text.is_empty():
		var flavor_lbl := Label.new()
		flavor_lbl.text = "\"%s\"" % card.flavor_text
		flavor_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var flavor_settings := LabelSettings.new()
		flavor_settings.font_size = 12
		flavor_settings.font_color = Color(0.76, 0.78, 0.85, 0.86)
		flavor_lbl.label_settings = flavor_settings
		body_vbox.add_child(flavor_lbl)

	# Key hint footer
	var key_lbl := Label.new()
	key_lbl.text = "[%d]  SELECT" % (index + 1)
	key_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var key_settings := LabelSettings.new()
	key_settings.font_size = 12
	key_settings.font_color = border_col.lightened(0.25)
	key_settings.outline_size = 2
	key_settings.outline_color = Color(0.03, 0.02, 0.05, 0.9)
	key_lbl.label_settings = key_settings
	body_vbox.add_child(key_lbl)

	# Bottom rarity gradient accent strip
	var bottom_strip := TextureRect.new()
	bottom_strip.custom_minimum_size = Vector2(0, 7)
	bottom_strip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bottom_strip.stretch_mode = TextureRect.STRETCH_SCALE
	bottom_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_strip.texture = _make_gradient_texture(grad_colors[0], grad_colors[1], Vector2(0.0, 0.5), Vector2(1.0, 0.5))
	layout.add_child(bottom_strip)

	# Hover scale feedback + click handler
	btn.mouse_entered.connect(func() -> void:
		if btn.disabled:
			return
		var t := create_tween()
		t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		t.tween_property(btn, ^"scale", Vector2(1.045, 1.045), 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	)
	btn.mouse_exited.connect(func() -> void:
		var t := create_tween()
		t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		t.tween_property(btn, ^"scale", Vector2.ONE, 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	)
	btn.pressed.connect(func() -> void:
		pick_card_at(index)
	)

	return btn


static func _make_card_style(bg: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(12)
	style.shadow_color = Color(border.r, border.g, border.b, 0.25)
	style.shadow_size = 10
	return style


static func _make_gradient_texture(
		start_color: Color,
		end_color: Color,
		fill_from: Vector2,
		fill_to: Vector2
) -> GradientTexture2D:
	var grad := Gradient.new()
	grad.colors = PackedColorArray([start_color, end_color])
	grad.offsets = PackedFloat32Array([0.0, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 256
	tex.height = 64
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = fill_from
	tex.fill_to = fill_to
	return tex
