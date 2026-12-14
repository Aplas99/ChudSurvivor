class_name PauseMenu
extends CanvasLayer

## Escape-key pause overlay. Runs with PROCESS_MODE_ALWAYS so it stays
## responsive while SceneTree.paused is true.

signal pause_toggled(is_paused: bool)
signal swap_character_requested

var card_draft: CardDraftOverlay

var _backdrop: ColorRect
var _resume_button: Button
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
		_backdrop.visible = true
		if _resume_button:
			_resume_button.grab_focus()
	else:
		get_tree().paused = false
		Engine.time_scale = _saved_time_scale
		Input.mouse_mode = _saved_mouse_mode
		_backdrop.visible = false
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
	panel.custom_minimum_size = Vector2(340, 0)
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


func _make_button(label_text: String, callback: Callable) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(0, 42)
	btn.add_theme_font_size_override(&"font_size", 16)
	btn.pressed.connect(callback)
	return btn
