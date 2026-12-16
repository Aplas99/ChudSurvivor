class_name PauseMenu
extends CanvasLayer

## Escape-key pause overlay. Runs with PROCESS_MODE_ALWAYS so it stays
## responsive while SceneTree.paused is true.

signal pause_toggled(is_paused: bool)
signal swap_character_requested

var card_draft: CardDraftOverlay
var dev_menu: Node

var _backdrop: ColorRect
var _resume_button: Button
var _volume_sliders: Dictionary[String, HSlider] = {}
var _volume_value_labels: Dictionary[String, Label] = {}
var _display_mode_btn: Button
var _ui_scale_slider: HSlider
var _ui_scale_label: Label
var _saved_time_scale: float = 1.0
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_backdrop.visible = false


func _input(event: InputEvent) -> void:
	if is_instance_valid(card_draft) and card_draft.is_draft_open():
		return
	if is_instance_valid(dev_menu) and dev_menu.has_method(&"is_menu_open") and bool(dev_menu.call(&"is_menu_open")):
		return
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.physical_keycode == KEY_ESCAPE:
			toggle_pause()
			get_viewport().set_input_as_handled()


func is_paused() -> bool:
	return get_tree().paused


func toggle_pause() -> void:
	set_paused(not get_tree().paused)


func set_paused(paused: bool) -> void:
	if get_tree().paused == paused:
		return
	if paused:
		_saved_time_scale = Engine.time_scale
		_saved_mouse_mode = Input.mouse_mode
		Engine.time_scale = 1.0
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_tree().paused = true
		_sync_volume_sliders()
		_sync_display_controls()
		_backdrop.visible = true
		AudioManager.play_ui_sfx(self, &"ui_pause_open")
		if _resume_button:
			_resume_button.grab_focus()
	else:
		get_tree().paused = false
		Engine.time_scale = _saved_time_scale
		Input.mouse_mode = _saved_mouse_mode
		_backdrop.visible = false
		AudioManager.play_ui_sfx(self, &"ui_pause_close")
	pause_toggled.emit(paused)


func _on_resume_pressed() -> void:
	set_paused(false)


func _on_swap_pressed() -> void:
	swap_character_requested.emit()
	set_paused(false)


func _on_restart_pressed() -> void:
	var feedback := HitFeedbackService.get_service(self)
	if feedback:
		feedback.reset_time_scale()
	else:
		Engine.time_scale = 1.0
	get_tree().paused = false
	_backdrop.visible = false
	get_tree().reload_current_scene()


func _on_quit_pressed() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	get_tree().quit()


func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.name = "Backdrop"
	_backdrop.color = Color(0.03, 0.02, 0.04, 0.68)
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380, 0)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.1, 0.08, 0.07, 0.94)
	panel_style.border_color = Color(0.76, 0.54, 0.28, 0.9)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(8)
	panel_style.content_margin_left = 28
	panel_style.content_margin_right = 28
	panel_style.content_margin_top = 24
	panel_style.content_margin_bottom = 24
	panel.add_theme_stylebox_override(&"panel", panel_style)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override(&"separation", 12)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var title_settings := LabelSettings.new()
	title_settings.font_size = 30
	title_settings.font_color = Color(0.98, 0.86, 0.64)
	title_settings.outline_size = 6
	title_settings.outline_color = Color(0.05, 0.03, 0.02)
	title.label_settings = title_settings
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "Press Escape to Resume"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override(&"font_size", 13)
	sub.add_theme_color_override(&"font_color", Color(0.78, 0.72, 0.64, 0.85))
	vbox.add_child(sub)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	vbox.add_child(spacer)

	_resume_button = _make_button("Resume", _on_resume_pressed)
	vbox.add_child(_resume_button)
	vbox.add_child(_make_button("Swap Character (Female / Male)", _on_swap_pressed))
	vbox.add_child(_make_button("Restart Level", _on_restart_pressed))
	vbox.add_child(_make_button("Quit Game", _on_quit_pressed))

	_build_audio_controls(vbox)
	_build_display_controls(vbox)


func _build_audio_controls(parent: VBoxContainer) -> void:
	var sep := HSeparator.new()
	parent.add_child(sep)

	var header := Label.new()
	header.text = "AUDIO"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override(&"font_size", 13)
	header.add_theme_color_override(&"font_color", Color(0.92, 0.80, 0.56, 0.92))
	parent.add_child(header)

	for bus_spec in [
		{"bus": "Master", "label": "Master", "preview": &"ui_click", "preview_bus": "UI"},
		{"bus": "SFX", "label": "SFX", "preview": &"sword_swing_light", "preview_bus": "SFX"},
		{"bus": "UI", "label": "UI", "preview": &"ui_click", "preview_bus": "UI"},
	]:
		var bus_name: String = bus_spec["bus"]
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 10)
		parent.add_child(row)

		var name_lbl := Label.new()
		name_lbl.text = bus_spec["label"]
		name_lbl.custom_minimum_size = Vector2(58, 0)
		name_lbl.add_theme_font_size_override(&"font_size", 14)
		name_lbl.add_theme_color_override(&"font_color", Color(0.90, 0.86, 0.78))
		row.add_child(name_lbl)

		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 100.0
		slider.step = 1.0
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(slider)

		var pct_lbl := Label.new()
		pct_lbl.custom_minimum_size = Vector2(42, 0)
		pct_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pct_lbl.add_theme_font_size_override(&"font_size", 13)
		pct_lbl.add_theme_color_override(&"font_color", Color(0.84, 0.78, 0.68))
		row.add_child(pct_lbl)

		_volume_sliders[bus_name] = slider
		_volume_value_labels[bus_name] = pct_lbl

		var preview_cue: StringName = bus_spec["preview"]
		var preview_bus: String = bus_spec["preview_bus"]
		slider.value_changed.connect(func(val: float) -> void:
			pct_lbl.text = "%d%%" % roundi(val)
			var audio := AudioManager.get_service(self)
			if audio:
				audio.set_bus_volume(bus_name, val / 100.0, false)
		)
		slider.drag_ended.connect(func(_changed: bool) -> void:
			var audio := AudioManager.get_service(self)
			if audio:
				audio.save_settings()
				audio.play(preview_cue, {"force_2d": true, "bus": preview_bus, "ignore_cooldown": true})
		)

	_sync_volume_sliders()


func _sync_volume_sliders() -> void:
	var audio := AudioManager.get_service(self)
	for bus_name in _volume_sliders.keys():
		var pct := roundf((audio.get_bus_volume(bus_name) if audio else 0.85) * 100.0)
		var slider := _volume_sliders[bus_name]
		if is_instance_valid(slider):
			slider.set_value_no_signal(pct)
		var lbl := _volume_value_labels.get(bus_name, null) as Label
		if is_instance_valid(lbl):
			lbl.text = "%d%%" % roundi(pct)


func _build_display_controls(parent: VBoxContainer) -> void:
	parent.add_child(HSeparator.new())

	var header := Label.new()
	header.text = "DISPLAY   [F11 / Alt+Enter]"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override(&"font_size", 13)
	header.add_theme_color_override(&"font_color", Color(0.92, 0.80, 0.56, 0.92))
	parent.add_child(header)

	_display_mode_btn = _make_button("Mode: Borderless Fullscreen", func() -> void:
		var dm := DisplayManager.get_service(self)
		if dm:
			dm.cycle_mode()
			_sync_display_controls()
	)
	_display_mode_btn.custom_minimum_size = Vector2(0, 34)
	_display_mode_btn.add_theme_font_size_override(&"font_size", 14)
	parent.add_child(_display_mode_btn)

	var scale_row := HBoxContainer.new()
	scale_row.add_theme_constant_override(&"separation", 10)
	parent.add_child(scale_row)

	var name_lbl := Label.new()
	name_lbl.text = "UI Scale"
	name_lbl.custom_minimum_size = Vector2(58, 0)
	name_lbl.add_theme_font_size_override(&"font_size", 14)
	name_lbl.add_theme_color_override(&"font_color", Color(0.90, 0.86, 0.78))
	scale_row.add_child(name_lbl)

	_ui_scale_slider = HSlider.new()
	_ui_scale_slider.min_value = 75.0
	_ui_scale_slider.max_value = 135.0
	_ui_scale_slider.step = 5.0
	_ui_scale_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ui_scale_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	scale_row.add_child(_ui_scale_slider)

	_ui_scale_label = Label.new()
	_ui_scale_label.custom_minimum_size = Vector2(42, 0)
	_ui_scale_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ui_scale_label.add_theme_font_size_override(&"font_size", 13)
	_ui_scale_label.add_theme_color_override(&"font_color", Color(0.84, 0.78, 0.68))
	scale_row.add_child(_ui_scale_label)

	_ui_scale_slider.value_changed.connect(func(val: float) -> void:
		_ui_scale_label.text = "%d%%" % roundi(val)
		var dm := DisplayManager.get_service(self)
		if dm:
			dm.set_ui_scale(val / 100.0, false)
	)
	_ui_scale_slider.drag_ended.connect(func(_changed: bool) -> void:
		var dm := DisplayManager.get_service(self)
		if dm:
			dm.save_settings()
	)

	_sync_display_controls()


func _sync_display_controls() -> void:
	var dm := DisplayManager.get_service(self)
	if is_instance_valid(_display_mode_btn):
		var mode_txt := dm.get_mode_name() if dm else "Borderless Fullscreen"
		_display_mode_btn.text = "Mode: %s" % mode_txt
	var pct := roundf((dm.ui_scale if dm else 1.0) * 100.0)
	if is_instance_valid(_ui_scale_slider):
		_ui_scale_slider.set_value_no_signal(pct)
	if is_instance_valid(_ui_scale_label):
		_ui_scale_label.text = "%d%%" % roundi(pct)


func _make_button(label_text: String, callback: Callable) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(0, 42)
	btn.add_theme_font_size_override(&"font_size", 16)
	btn.mouse_entered.connect(func() -> void:
		AudioManager.play_ui_sfx(self, &"ui_hover")
	)
	btn.pressed.connect(func() -> void:
		AudioManager.play_ui_sfx(self, &"ui_click")
		callback.call()
	)
	return btn
