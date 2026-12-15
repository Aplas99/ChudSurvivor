class_name PlayerHud
extends CanvasLayer

## Combat HUD showing player HP, MP, XP/Level bar, wave/kills progress,
## controls hint, and the Hold-Tab StatsOverlay.

@export var player: Player3D:
	set(value):
		player = value
		if is_instance_valid(stats_overlay):
			stats_overlay.player = player
@export var spawner: EnemySpawner

const MARGIN := Vector2(24, 20)
const BAR_SIZE := Vector2(280, 18)
const XP_BAR_HEIGHT := 14.0
const HP_COLOR := Color(0.78, 0.14, 0.18)
const MP_COLOR := Color(0.22, 0.44, 0.95)
const MP_REGEN_COLOR := Color(0.45, 0.68, 1.0)
const XP_COLOR := Color(0.88, 0.68, 0.16)
const BACK_COLOR := Color(0.05, 0.03, 0.06, 0.82)

var stats_overlay: StatsOverlay

var _canvas: Control
var _hint_label: Label
var _wave_label: Label


func _ready() -> void:
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_bars)
	add_child(_canvas)

	_hint_label = Label.new()
	var settings := LabelSettings.new()
	settings.font_size = 14
	settings.font_color = Color(0.92, 0.88, 0.8, 0.85)
	settings.outline_size = 4
	settings.outline_color = BACK_COLOR
	_hint_label.label_settings = settings
	_hint_label.position = MARGIN + Vector2(0, BAR_SIZE.y * 2 + XP_BAR_HEIGHT + 54)
	_hint_label.text = "LMB/Space: Combo  |  RMB/K: Block/Parry  |  Shift: Dodge  |  F: Dash  |  Tab: Stats  |  C: Swap  |  Esc: Pause"
	add_child(_hint_label)

	_wave_label = Label.new()
	var wave_settings := LabelSettings.new()
	wave_settings.font_size = 20
	wave_settings.font_color = Color(0.98, 0.85, 0.56)
	wave_settings.outline_size = 5
	wave_settings.outline_color = BACK_COLOR
	_wave_label.label_settings = wave_settings
	_wave_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_wave_label.offset_left = -460
	_wave_label.offset_right = -24
	_wave_label.offset_top = 20
	_wave_label.offset_bottom = 56
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_wave_label)

	stats_overlay = StatsOverlay.new()
	stats_overlay.name = "StatsOverlay"
	stats_overlay.player = player
	add_child(stats_overlay)


func _process(_delta: float) -> void:
	if is_instance_valid(player):
		_canvas.queue_redraw()
	if is_instance_valid(spawner):
		_wave_label.text = "WAVE %d   |   ALIVE: %d   |   SLAIN: %d" % [
			spawner.current_wave,
			spawner.get_active_count(),
			spawner.total_kills,
		]


func _draw_bars() -> void:
	if not is_instance_valid(player):
		return
	var y := MARGIN.y
	var health := player.health
	if health:
		_draw_bar(
			Vector2(MARGIN.x, y),
			BAR_SIZE,
			health.current_health / maxf(health.max_health, 1.0),
			HP_COLOR,
			"HP  %d / %d" % [roundi(health.current_health), roundi(health.max_health)],
			13
		)
		y += BAR_SIZE.y + 8.0

	var mana := player.mana
	if mana:
		_draw_bar(
			Vector2(MARGIN.x, y),
			BAR_SIZE,
			mana.current_mana / maxf(mana.max_mana, 1.0),
			MP_REGEN_COLOR if mana.is_regenerating() else MP_COLOR,
			"MP  %d / %d" % [roundi(mana.current_mana), roundi(mana.max_mana)],
			13
		)
		y += BAR_SIZE.y + 8.0

	var xp := player.experience
	if xp:
		_draw_bar(
			Vector2(MARGIN.x, y),
			Vector2(BAR_SIZE.x, XP_BAR_HEIGHT),
			xp.get_progress_ratio(),
			XP_COLOR,
			"LV %d   XP %d / %d" % [xp.level, roundi(xp.current_xp), roundi(xp.xp_to_next)],
			11
		)
		y += XP_BAR_HEIGHT + 10.0

	# Passive ability slots (2 slots: Frost Orbit / Burn Aura)
	if player.passives:
		var slot_w := 134.0
		var slot_h := 22.0
		var font := ThemeDB.fallback_font
		for i in player.passives.max_slots:
			var sx := MARGIN.x + float(i) * (slot_w + 12.0)
			var rect := Rect2(Vector2(sx, y), Vector2(slot_w, slot_h))
			_canvas.draw_rect(rect, BACK_COLOR)
			if i < player.passives.equipped_ids.size():
				var pid := player.passives.equipped_ids[i]
				var lvl := player.passives.get_passive_level(pid)
				var accent := Color(0.32, 0.78, 1.0, 0.9) if pid == &"frost_orbit" else Color(1.0, 0.45, 0.18, 0.9)
				_canvas.draw_rect(Rect2(Vector2(sx, y), Vector2(4.0, slot_h)), accent)
				var label_name := String(pid).replace("_", " ").capitalize()
				_canvas.draw_string(font, Vector2(sx + 10.0, y + 15.0), "%s Lv%d" % [label_name, lvl], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.94))
			else:
				_canvas.draw_string(font, Vector2(sx + 8.0, y + 15.0), "Passive Slot %d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.65, 0.68, 0.75, 0.65))

	# Live Bullet Time bar
	var feedback := HitFeedbackService.get_service(self)
	if feedback and feedback.is_bullet_time_active():
		var rem := feedback.get_bullet_time_remaining()
		var max_bt := player.defense.get_effective_bullet_time_duration() if player.defense else 1.15
		_draw_bar(
			Vector2(MARGIN.x, y + 30.0),
			Vector2(BAR_SIZE.x, 12.0),
			rem / maxf(max_bt, 0.1),
			Color(0.35, 0.88, 1.0),
			"BULLET TIME  %.2fs" % rem,
			10
		)


func _draw_bar(at: Vector2, bar_size: Vector2, ratio: float, color: Color, text: String, font_size: int) -> void:
	_canvas.draw_rect(Rect2(at - Vector2(2, 2), bar_size + Vector2(4, 4)), BACK_COLOR)
	_canvas.draw_rect(Rect2(at, Vector2(bar_size.x * clampf(ratio, 0.0, 1.0), bar_size.y)), color)
	var font := ThemeDB.fallback_font
	_canvas.draw_string(
		font,
		at + Vector2(8, bar_size.y - 3),
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		font_size,
		Color(1, 1, 1, 0.94)
	)
