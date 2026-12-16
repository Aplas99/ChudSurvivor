class_name DisplayManager
extends Node

## Autoload (Display). Automatically scales the game window and logical UI canvas
## to match any monitor resolution (1080p, 2560x1440, 4K, ultrawide) while keeping
## 3D rendering at full native DPI resolution.
##
## Controls:
##   - F11 or Alt+Enter: Toggle between Borderless Fullscreen and Windowed (85% monitor)
##   - Pause Menu -> DISPLAY: Switch Fullscreen / Maximized / Windowed & tune UI Scale

signal display_changed

enum ScreenMode {
	FULLSCREEN,
	MAXIMIZED,
	WINDOWED,
}

const SETTINGS_PATH := "user://display_settings.cfg"
const BASE_UI_SIZE := Vector2i(1280, 720)

static var _instance: DisplayManager

var current_mode: ScreenMode = ScreenMode.FULLSCREEN
var ui_scale: float = 1.0


static func get_service(from: Node) -> DisplayManager:
	if is_instance_valid(_instance):
		return _instance
	if from and from.is_inside_tree():
		var existing := from.get_tree().root.get_node_or_null(^"Display")
		if existing is DisplayManager:
			_instance = existing as DisplayManager
			return _instance
	return null


func _ready() -> void:
	_instance = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_settings()
	_configure_content_scale()
	if not _is_headless():
		apply_mode(current_mode, false)


func _input(event: InputEvent) -> void:
	if _is_headless():
		return
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			var is_f11 := key_ev.physical_keycode == KEY_F11
			var is_alt_enter := key_ev.alt_pressed and (key_ev.physical_keycode == KEY_ENTER or key_ev.physical_keycode == KEY_KP_ENTER)
			if is_f11 or is_alt_enter:
				toggle_fullscreen()
				get_viewport().set_input_as_handled()


func toggle_fullscreen() -> void:
	if current_mode == ScreenMode.FULLSCREEN:
		apply_mode(ScreenMode.WINDOWED, true)
	else:
		apply_mode(ScreenMode.FULLSCREEN, true)


func cycle_mode() -> void:
	var next_idx := (int(current_mode) + 1) % 3
	apply_mode(next_idx as ScreenMode, true)


func get_mode_name(mode: ScreenMode = current_mode) -> String:
	match mode:
		ScreenMode.FULLSCREEN:
			return "Borderless Fullscreen"
		ScreenMode.MAXIMIZED:
			return "Maximized Window"
		ScreenMode.WINDOWED:
			return "Windowed (85%)"
	return "Fullscreen"


func apply_mode(mode: ScreenMode, persist: bool = true) -> void:
	current_mode = mode
	_configure_content_scale()
	if not _is_headless():
		var win := get_window()
		var screen_idx := DisplayServer.window_get_current_screen()
		var usable := DisplayServer.screen_get_usable_rect(screen_idx)
		match current_mode:
			ScreenMode.FULLSCREEN:
				win.mode = Window.MODE_FULLSCREEN
			ScreenMode.MAXIMIZED:
				win.mode = Window.MODE_MAXIMIZED
			ScreenMode.WINDOWED:
				win.mode = Window.MODE_WINDOWED
				var target_w := maxi(roundi(float(usable.size.x) * 0.85), 960)
				var target_h := maxi(roundi(float(usable.size.y) * 0.85), 540)
				win.size = Vector2i(target_w, target_h)
				win.position = usable.position + (usable.size - win.size) / 2
	if persist:
		save_settings()
	display_changed.emit()


func set_ui_scale(new_scale: float, persist: bool = true) -> void:
	ui_scale = clampf(new_scale, 0.75, 1.35)
	_configure_content_scale()
	if persist:
		save_settings()
	display_changed.emit()


func get_monitor_resolution() -> Vector2i:
	if _is_headless():
		return BASE_UI_SIZE
	var screen_idx := DisplayServer.window_get_current_screen()
	return DisplayServer.screen_get_size(screen_idx)


func save_settings() -> void:
	if _is_headless():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("display", "mode", int(current_mode))
	cfg.set_value("display", "ui_scale", ui_scale)
	cfg.save(SETTINGS_PATH)


func _load_settings() -> void:
	if _is_headless():
		return
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	current_mode = clampi(int(cfg.get_value("display", "mode", int(ScreenMode.FULLSCREEN))), 0, 2) as ScreenMode
	ui_scale = clampf(float(cfg.get_value("display", "ui_scale", 1.0)), 0.75, 1.35)


func _configure_content_scale() -> void:
	var root_win := get_tree().root if is_inside_tree() else null
	if root_win == null:
		return
	root_win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root_win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root_win.content_scale_size = BASE_UI_SIZE
	root_win.content_scale_factor = ui_scale


static func _is_headless() -> bool:
	return DisplayServer.get_name() == "headless"
