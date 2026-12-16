class_name PlayerHud
extends CanvasLayer

## Bottom-center ARPG/MOBA combat HUD cluster.
## Anchors HP, MP, XP/Level, the 2 Passive Ability slots (Frost Orbit / Burn Aura),
## the equipped Combo 3 Finisher badge (+ "Finisher Ready!" indicator when primed
## by Perfect Dodge), and the live Bullet Time bar cleanly to the bottom of the
## viewport via get_viewport_rect().size. Keeps Wave/Alive/Slain at top-right and
## provides a subtle toggleable controls hint (F1) in the bottom-left corner.

@export var player: Player3D:
	set(value):
		player = value
		if is_instance_valid(stats_overlay):
			stats_overlay.player = player
@export var spawner: EnemySpawner

const BOTTOM_MARGIN := 14.0
const CLUSTER_WIDTH := 512.0
const CLUSTER_PAD_X := 14.0
const CLUSTER_PAD_Y := 10.0
const INNER_WIDTH := CLUSTER_WIDTH - CLUSTER_PAD_X * 2.0

const SLOT_HEIGHT := 34.0
const SLOT_GAP := 8.0
const HP_HEIGHT := 20.0
const MP_HEIGHT := 15.0
const XP_HEIGHT := 14.0
const ROW_GAP := 6.0
const BT_WIDTH := 288.0
const BT_HEIGHT := 15.0

const TRAY_BG := Color(0.05, 0.04, 0.07, 0.84)
const TRAY_BORDER := Color(0.56, 0.45, 0.28, 0.72)
const TRACK_BG := Color(0.03, 0.02, 0.05, 0.92)
const TRACK_BORDER := Color(0.24, 0.22, 0.28, 0.75)
const SLOT_BG := Color(0.07, 0.06, 0.10, 0.92)
const SLOT_BORDER_EMPTY := Color(0.30, 0.29, 0.36, 0.55)

const HP_COLOR := Color(0.80, 0.15, 0.20)
const MP_COLOR := Color(0.22, 0.46, 0.96)
const MP_REGEN_COLOR := Color(0.42, 0.74, 1.0)
const XP_COLOR := Color(0.90, 0.68, 0.16)
const BT_COLOR := Color(0.32, 0.90, 1.0)
const READY_GOLD := Color(1.0, 0.84, 0.26)
const OUTLINE_COLOR := Color(0.04, 0.02, 0.06, 0.92)

var stats_overlay: StatsOverlay

var _canvas: Control
var _wave_panel: PanelContainer
var _wave_label: Label
var _hint_panel: PanelContainer
var _hint_label: Label
var _hints_expanded: bool = true
var _last_cluster_rect: Rect2 = Rect2()
var _last_boss_bar_rect: Rect2 = Rect2()
var _boss_lag_ratio: float = 1.0
var _tracked_boss_id: int = 0
var _tray_style: StyleBoxFlat
var _slot_style: StyleBoxFlat


func _ready() -> void:
	_tray_style = _make_box_style(TRAY_BG, TRAY_BORDER, 2, 10)
	_slot_style = _make_box_style(SLOT_BG, SLOT_BORDER_EMPTY, 1, 6)

	_canvas = Control.new()
	_canvas.name = "HudCanvas"
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_hud)
	_canvas.resized.connect(_canvas.queue_redraw)
	add_child(_canvas)

	_build_wave_counter()
	_build_controls_corner()

	stats_overlay = StatsOverlay.new()
	stats_overlay.name = "StatsOverlay"
	stats_overlay.player = player
	add_child(stats_overlay)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.physical_keycode == KEY_F1:
			toggle_controls_hint()
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	var boss := _find_active_boss()
	if boss != null and boss.health != null:
		var bid := boss.get_instance_id()
		var ratio := clampf(boss.health.current_health / maxf(boss.health.max_health, 1.0), 0.0, 1.0)
		if bid != _tracked_boss_id:
			_tracked_boss_id = bid
			_boss_lag_ratio = ratio
		elif ratio > _boss_lag_ratio:
			_boss_lag_ratio = ratio
		else:
			_boss_lag_ratio = move_toward(_boss_lag_ratio, ratio, delta * 0.42)
	else:
		_tracked_boss_id = 0
		_boss_lag_ratio = 1.0

	if is_instance_valid(player) or boss != null:
		_canvas.queue_redraw()
	if is_instance_valid(spawner):
		_wave_panel.visible = true
		_wave_label.text = "WAVE %d   |   ALIVE: %d   |   SLAIN: %d" % [
			spawner.current_wave,
			spawner.get_active_count(),
			spawner.total_kills,
		]
	else:
		_wave_panel.visible = false


func toggle_controls_hint() -> void:
	set_controls_hint_expanded(not _hints_expanded)


func set_controls_hint_expanded(expanded: bool) -> void:
	_hints_expanded = expanded
	if _hint_label == null:
		return
	if _hints_expanded:
		_hint_label.text = (
			"LMB / Space: Combo   •   RMB / K: Block/Parry\n"
			+ "Shift: Dodge   •   F: Sword Dash   •   Tab: Stats\n"
			+ "E: Shrine   •   C: Swap   •   ~: Dev   •   Esc: Pause   •   F1: Hide"
		)
	else:
		_hint_label.text = "[F1] Controls"
	if _hint_panel:
		_hint_panel.reset_size()


func is_controls_hint_expanded() -> bool:
	return _hints_expanded


func get_hud_cluster_rect() -> Rect2:
	return _last_cluster_rect


func get_boss_bar_rect() -> Rect2:
	return _last_boss_bar_rect


## Resolves the player's currently equipped Combo 3 Finisher ID cleanly from
## CardLoadoutComponent (or most recently picked finisher card).
func get_equipped_finisher_id() -> StringName:
	if not is_instance_valid(player) or player.cards == null:
		return &""
	var cards := player.cards
	for prop_name: StringName in [&"combo_finisher_id", &"active_combo3_finisher", &"equipped_finisher_id", &"finisher_id"]:
		var val: Variant = cards.get(prop_name)
		if val is StringName and not (val as StringName).is_empty():
			return val as StringName
		if val is String and not (val as String).is_empty():
			return StringName(val as String)
	for i in range(cards.collected_cards.size() - 1, -1, -1):
		var card := cards.collected_cards[i]
		if card != null and not card.finisher_grant_id.is_empty():
			return card.finisher_grant_id
	return &""


## Returns true when Combo 3 Finisher is primed by a Perfect Dodge.
func is_finisher_ready() -> bool:
	if not is_instance_valid(player):
		return false
	if player.get(&"next_attack_is_finisher") == true:
		return true
	if player.has_method(&"is_finisher_primed") and bool(player.call(&"is_finisher_primed")):
		return true
	for prop_name: StringName in [&"finisher_primed", &"combo_finisher_primed", &"next_attack_finisher"]:
		if player.get(prop_name) == true:
			return true
	if player.defense != null:
		if player.defense.has_method(&"is_finisher_primed") and bool(player.defense.call(&"is_finisher_primed")):
			return true
		if player.defense.get(&"finisher_primed") == true:
			return true
	return false


func _build_wave_counter() -> void:
	_wave_panel = PanelContainer.new()
	_wave_panel.name = "WavePanel"
	_wave_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wave_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_wave_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_wave_panel.grow_vertical = Control.GROW_DIRECTION_END
	_wave_panel.offset_left = -18.0
	_wave_panel.offset_right = -18.0
	_wave_panel.offset_top = 14.0
	_wave_panel.offset_bottom = 14.0
	var style := _make_box_style(Color(0.05, 0.04, 0.07, 0.78), Color(0.76, 0.56, 0.28, 0.65), 1, 8)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	_wave_panel.add_theme_stylebox_override(&"panel", style)
	add_child(_wave_panel)

	_wave_label = Label.new()
	_wave_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wave_settings := LabelSettings.new()
	wave_settings.font_size = 16
	wave_settings.font_color = Color(0.98, 0.86, 0.58)
	wave_settings.outline_size = 4
	wave_settings.outline_color = OUTLINE_COLOR
	_wave_label.label_settings = wave_settings
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_wave_panel.add_child(_wave_label)


func _build_controls_corner() -> void:
	_hint_panel = PanelContainer.new()
	_hint_panel.name = "ControlsHintPanel"
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_hint_panel.grow_horizontal = Control.GROW_DIRECTION_END
	_hint_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint_panel.offset_left = 14.0
	_hint_panel.offset_right = 14.0
	_hint_panel.offset_top = -14.0
	_hint_panel.offset_bottom = -14.0
	var style := _make_box_style(Color(0.04, 0.03, 0.06, 0.58), Color(0.45, 0.42, 0.48, 0.35), 1, 6)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	_hint_panel.add_theme_stylebox_override(&"panel", style)
	add_child(_hint_panel)

	_hint_label = Label.new()
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var settings := LabelSettings.new()
	settings.font_size = 11
	settings.font_color = Color(0.86, 0.84, 0.80, 0.78)
	settings.outline_size = 3
	settings.outline_color = OUTLINE_COLOR
	_hint_label.label_settings = settings
	_hint_panel.add_child(_hint_label)
	set_controls_hint_expanded(true)


func _draw_hud() -> void:
	if not is_instance_valid(player):
		return

	var vp := _canvas.get_viewport_rect().size
	if vp.x <= 1.0 or vp.y <= 1.0:
		return

	var scale_fit := clampf((vp.x - 32.0) / CLUSTER_WIDTH, 0.65, 1.0)
	var cluster_w := CLUSTER_WIDTH * scale_fit
	var pad_x := CLUSTER_PAD_X * scale_fit
	var inner_w := cluster_w - pad_x * 2.0

	var content_h := SLOT_HEIGHT + ROW_GAP + HP_HEIGHT + ROW_GAP + MP_HEIGHT + ROW_GAP + XP_HEIGHT
	var cluster_h := content_h + CLUSTER_PAD_Y * 2.0

	var cluster_x := roundf((vp.x - cluster_w) * 0.5)
	var cluster_y := roundf(vp.y - BOTTOM_MARGIN - cluster_h)
	_last_cluster_rect = Rect2(Vector2(cluster_x, cluster_y), Vector2(cluster_w, cluster_h))

	# Outer dark ARPG/MOBA frame
	_canvas.draw_style_box(_tray_style, _last_cluster_rect)

	var x := cluster_x + pad_x
	var y := cluster_y + CLUSTER_PAD_Y

	# Row 1: 2 Passive Ability slots + Equipped Combo 3 Finisher badge
	_draw_ability_row(x, y, inner_w)
	y += SLOT_HEIGHT + ROW_GAP

	# Row 2: HP Bar (+ Aegis Shield overlay if active)
	var health := player.health
	if health:
		var shield_hp := player.powerups.shield_hp if (player.powerups and player.powerups.has_buff(&"shield")) else 0.0
		var hp_label := "HP  %d / %d" % [roundi(health.current_health), roundi(health.max_health)]
		var right_hp := "+%d SHD" % roundi(shield_hp) if shield_hp > 0.0 else ""
		_draw_bar(
			Vector2(x, y),
			Vector2(inner_w, HP_HEIGHT),
			health.current_health / maxf(health.max_health, 1.0),
			HP_COLOR,
			hp_label,
			right_hp,
			13
		)
		if shield_hp > 0.0:
			var shd_ratio := clampf(shield_hp / maxf(health.max_health, 1.0), 0.0, 1.0)
			_canvas.draw_rect(Rect2(Vector2(x, y), Vector2(inner_w * shd_ratio, 4.0)), Color(0.32, 0.96, 0.68, 0.95))
	y += HP_HEIGHT + ROW_GAP

	# Row 3: MP Bar
	var mana := player.mana
	if mana:
		_draw_bar(
			Vector2(x, y),
			Vector2(inner_w, MP_HEIGHT),
			mana.current_mana / maxf(mana.max_mana, 1.0),
			MP_REGEN_COLOR if mana.is_regenerating() else MP_COLOR,
			"MP  %d / %d" % [roundi(mana.current_mana), roundi(mana.max_mana)],
			"",
			11
		)
	y += MP_HEIGHT + ROW_GAP

	# Row 4: XP / Level Bar
	var xp := player.experience
	if xp:
		_draw_bar(
			Vector2(x, y),
			Vector2(inner_w, XP_HEIGHT),
			xp.get_progress_ratio(),
			XP_COLOR,
			"LV %d" % xp.level,
			"XP %d / %d" % [roundi(xp.current_xp), roundi(xp.xp_to_next)],
			11
		)

	# Floating Bullet Time bar directly above the bottom-center cluster when active.
	# Aligns over the left 2 slots whenever "FINISHER READY!" is also shown above
	# slot 3 so the two banners never overlap; otherwise centers cleanly.
	var feedback := HitFeedbackService.get_service(self)
	if feedback and feedback.is_bullet_time_active():
		var rem := feedback.get_bullet_time_remaining()
		var max_bt := player.defense.get_effective_bullet_time_duration() if player.defense else 1.15
		var slot_w := (inner_w - SLOT_GAP * 2.0) / 3.0
		var bt_w := (slot_w * 2.0 + SLOT_GAP) if is_finisher_ready() else minf(BT_WIDTH, inner_w)
		var bt_x := x if is_finisher_ready() else roundf((vp.x - bt_w) * 0.5)
		var bt_y := cluster_y - BT_HEIGHT - 10.0
		var pulse := 0.72 + 0.28 * sin(float(Time.get_ticks_msec()) * 0.014)
		var glow_rect := Rect2(Vector2(bt_x - 3.0, bt_y - 3.0), Vector2(bt_w + 6.0, BT_HEIGHT + 6.0))
		_canvas.draw_rect(glow_rect, Color(BT_COLOR.r, BT_COLOR.g, BT_COLOR.b, 0.24 * pulse))
		_draw_bar(
			Vector2(bt_x, bt_y),
			Vector2(bt_w, BT_HEIGHT),
			rem / maxf(max_bt, 0.1),
			BT_COLOR,
			"BULLET TIME",
			"%.2fs" % rem,
			11
		)

	_draw_boss_bar(vp)
	_draw_world_buffs_strip(x, cluster_y, inner_w)


func _find_active_boss() -> BossMonster3D:
	if is_instance_valid(spawner):
		var primary := spawner.get_primary_boss()
		if primary != null:
			return primary
	if is_inside_tree():
		for node in get_tree().get_nodes_in_group(&"bosses"):
			if node is BossMonster3D:
				var b := node as BossMonster3D
				if b.health and not b.health.is_dead():
					return b
	return null


func _draw_boss_bar(vp: Vector2) -> void:
	var boss := _find_active_boss()
	if boss == null or boss.health == null:
		_last_boss_bar_rect = Rect2()
		return

	var bar_w := minf(560.0, vp.x - 160.0)
	var bar_h := 22.0
	var x := roundf((vp.x - bar_w) * 0.5)
	var y := 42.0
	var font := ThemeDB.fallback_font
	_last_boss_bar_rect = Rect2(Vector2(x, y), Vector2(bar_w, bar_h))

	# Subtle dark tray header behind Boss Name & Bar
	var tray_rect := Rect2(Vector2(x - 14.0, y - 28.0), Vector2(bar_w + 28.0, bar_h + 38.0))
	_canvas.draw_style_box(_tray_style, tray_rect)

	var header := "%s  —  %s" % [boss.boss_name, boss.boss_title]
	_canvas.draw_string(font, Vector2(x + 1.0, y - 8.0), header, HORIZONTAL_ALIGNMENT_CENTER, bar_w, 15, OUTLINE_COLOR)
	_canvas.draw_string(font, Vector2(x, y - 9.0), header, HORIZONTAL_ALIGNMENT_CENTER, bar_w, 15, READY_GOLD)

	var track_rect := Rect2(Vector2(x, y), Vector2(bar_w, bar_h))
	_canvas.draw_rect(track_rect, TRACK_BG)

	var ratio := clampf(boss.health.current_health / maxf(boss.health.max_health, 1.0), 0.0, 1.0)
	var lag_w := bar_w * clampf(_boss_lag_ratio, 0.0, 1.0)
	var fill_w := bar_w * ratio
	if lag_w > 0.5:
		_canvas.draw_rect(Rect2(Vector2(x, y), Vector2(lag_w, bar_h)), Color(1.0, 0.84, 0.36, 0.90))
	if fill_w > 0.5:
		_canvas.draw_rect(Rect2(Vector2(x, y), Vector2(fill_w, bar_h)), Color(0.86, 0.12, 0.18, 1.0))
		_canvas.draw_rect(Rect2(Vector2(x, y), Vector2(fill_w, maxf(bar_h * 0.32, 3.0))), Color(1.0, 1.0, 1.0, 0.18))
	_canvas.draw_rect(track_rect, Color(0.95, 0.72, 0.22, 0.92), false, 1.5)

	var hp_text := "%s / %s" % [
		CombatScaling.format_number(boss.health.current_health),
		CombatScaling.format_number(boss.health.max_health),
	]
	var baseline_y := y + bar_h * 0.5 + 13.0 * 0.36
	_canvas.draw_string(font, Vector2(x + 1.0, baseline_y + 1.0), hp_text, HORIZONTAL_ALIGNMENT_CENTER, bar_w, 13, OUTLINE_COLOR)
	_canvas.draw_string(font, Vector2(x, baseline_y), hp_text, HORIZONTAL_ALIGNMENT_CENTER, bar_w, 13, Color(1.0, 1.0, 1.0, 0.98))


func _draw_ability_row(x: float, y: float, total_w: float) -> void:
	var slot_count := 3
	var slot_w := (total_w - SLOT_GAP * float(slot_count - 1)) / float(slot_count)
	var max_passives := player.passives.max_slots if player.passives else 2

	# 2 Passive Ability Slots (Frost Orbit / Burn Aura)
	for i in mini(max_passives, 2):
		var sx := x + float(i) * (slot_w + SLOT_GAP)
		var rect := Rect2(Vector2(sx, y), Vector2(slot_w, SLOT_HEIGHT))
		_draw_passive_slot(rect, i)

	# 3rd Slot: Equipped Combo 3 Finisher badge + "Finisher Ready!" indicator
	var fx := x + 2.0 * (slot_w + SLOT_GAP)
	var finisher_rect := Rect2(Vector2(fx, y), Vector2(slot_w, SLOT_HEIGHT))
	_draw_finisher_badge(finisher_rect)


func _draw_passive_slot(rect: Rect2, slot_index: int) -> void:
	_canvas.draw_style_box(_slot_style, rect)
	var font := ThemeDB.fallback_font
	var cat: StringName = &"aura" if slot_index == 0 else &"projectile"
	var cat_label := "AURA SLOT" if slot_index == 0 else "PROJECTILE SLOT"
	var pid: StringName = player.passives.get_passive_in_category(cat) if player.passives else &""

	if not pid.is_empty():
		var lvl := player.passives.get_passive_level(pid)
		var inf_info: Dictionary = player.cards.get_ability_infusion_info(pid) if player.cards else {}
		var inf_name: String = String(inf_info.get("name", "")) if not String(inf_info.get("id", "")).is_empty() else ""
		var accent: Color = inf_info.get("color", _get_passive_accent(pid)) if not inf_name.is_empty() else _get_passive_accent(pid)
		_canvas.draw_rect(Rect2(rect.position, Vector2(4.0, rect.size.y)), accent)
		_canvas.draw_rect(Rect2(rect.position + Vector2(4.0, 0.0), Vector2(rect.size.x - 4.0, rect.size.y)), Color(accent.r, accent.g, accent.b, 0.11))
		_canvas.draw_rect(rect, Color(accent.r, accent.g, accent.b, 0.65), false, 1.0)

		var label_name := String(pid).replace("_", " ").capitalize()
		var header := ("%s • %s" % [cat_label.split(" ")[0], inf_name.to_upper()]) if not inf_name.is_empty() else cat_label
		_canvas.draw_string(
			font,
			rect.position + Vector2(10.0, 14.0),
			header,
			HORIZONTAL_ALIGNMENT_LEFT,
			rect.size.x - 16.0,
			9,
			Color(accent.r, accent.g, accent.b, 0.94)
		)
		_canvas.draw_string(
			font,
			rect.position + Vector2(10.0, 28.0),
			"%s  Lv%d" % [label_name, lvl],
			HORIZONTAL_ALIGNMENT_LEFT,
			rect.size.x - 14.0,
			12,
			Color(1.0, 1.0, 1.0, 0.96)
		)
	else:
		_canvas.draw_string(
			font,
			rect.position + Vector2(10.0, 14.0),
			cat_label,
			HORIZONTAL_ALIGNMENT_LEFT,
			rect.size.x - 16.0,
			9,
			Color(0.55, 0.57, 0.64, 0.65)
		)
		_canvas.draw_string(
			font,
			rect.position + Vector2(10.0, 28.0),
			"Empty Slot",
			HORIZONTAL_ALIGNMENT_LEFT,
			rect.size.x - 14.0,
			11,
			Color(0.58, 0.60, 0.68, 0.60)
		)


func _draw_world_buffs_strip(x: float, cluster_y: float, inner_w: float) -> void:
	if not is_instance_valid(player):
		return
	var pills: Array[Dictionary] = []
	if player.powerups:
		for bid: StringName in [&"frenzy", &"mana_surge", &"shield"]:
			if player.powerups.has_buff(bid):
				pills.append({
					"text": "%s %.1fs" % [FloorPowerup3D.get_display_name(bid), player.powerups.get_remaining(bid)],
					"color": FloorPowerup3D.get_color(bid),
				})
	if player.relics and not player.relics.collected_relics.is_empty():
		pills.append({
			"text": "RELICS: %d" % player.relics.collected_relics.size(),
			"color": READY_GOLD,
		})
	if pills.is_empty():
		return

	var font := ThemeDB.fallback_font
	var pill_h := 16.0
	var feedback := HitFeedbackService.get_service(self)
	var offset_above := (BT_HEIGHT + 16.0) if (feedback and feedback.is_bullet_time_active()) else 8.0
	var py := cluster_y - offset_above - pill_h
	var px := x
	for p in pills:
		var txt: String = p["text"]
		var col: Color = p["color"]
		var pw := clampf(float(txt.length()) * 6.8 + 14.0, 74.0, inner_w * 0.48)
		var r := Rect2(Vector2(px, py), Vector2(pw, pill_h))
		_canvas.draw_rect(r, Color(0.05, 0.04, 0.08, 0.85))
		_canvas.draw_rect(r, Color(col.r, col.g, col.b, 0.8), false, 1.0)
		_canvas.draw_string(font, Vector2(px + 7.0, py + 12.0), txt, HORIZONTAL_ALIGNMENT_LEFT, pw - 10.0, 10, col)
		px += pw + 6.0


func _draw_finisher_badge(rect: Rect2) -> void:
	var finisher_id := get_equipped_finisher_id()
	var display_name := ComboFinisherRegistry.get_display_name(finisher_id)
	var accent := _get_finisher_accent(finisher_id)
	var primed := is_finisher_ready()
	var font := ThemeDB.fallback_font

	_canvas.draw_style_box(_slot_style, rect)
	var pulse := 0.65 + 0.35 * sin(float(Time.get_ticks_msec()) * 0.016)
	var border_color := READY_GOLD if primed else Color(accent.r, accent.g, accent.b, 0.72)
	var fill_alpha := (0.26 * pulse) if primed else 0.12

	_canvas.draw_rect(Rect2(rect.position, Vector2(4.0, rect.size.y)), READY_GOLD if primed else accent)
	_canvas.draw_rect(
		Rect2(rect.position + Vector2(4.0, 0.0), Vector2(rect.size.x - 4.0, rect.size.y)),
		Color(border_color.r, border_color.g, border_color.b, fill_alpha)
	)
	_canvas.draw_rect(rect, border_color, false, 2.0 if primed else 1.0)

	_canvas.draw_string(
		font,
		rect.position + Vector2(10.0, 14.0),
		"COMBO 3 FINISHER",
		HORIZONTAL_ALIGNMENT_LEFT,
		rect.size.x - 16.0,
		9,
		READY_GOLD if primed else Color(accent.r, accent.g, accent.b, 0.94)
	)
	_canvas.draw_string(
		font,
		rect.position + Vector2(10.0, 28.0),
		display_name,
		HORIZONTAL_ALIGNMENT_LEFT,
		rect.size.x - 14.0,
		12,
		Color(1.0, 0.98, 0.92, 0.98)
	)

	if primed:
		# Glowing "FINISHER READY!" badge aligned cleanly above the Finisher slot
		var pill_h := 19.0
		var pill_w := rect.size.x
		var pill_pos := Vector2(rect.position.x, _last_cluster_rect.position.y - pill_h - 8.0)
		var pill_rect := Rect2(pill_pos, Vector2(pill_w, pill_h))
		_canvas.draw_rect(
			Rect2(pill_pos - Vector2(2.0, 2.0), Vector2(pill_w + 4.0, pill_h + 4.0)),
			Color(READY_GOLD.r, READY_GOLD.g, READY_GOLD.b, 0.30 * pulse)
		)
		_canvas.draw_rect(pill_rect, Color(0.14, 0.09, 0.03, 0.94))
		_canvas.draw_rect(pill_rect, READY_GOLD, false, 1.5)
		_canvas.draw_string(
			font,
			pill_pos + Vector2(0.0, 14.0),
			"FINISHER READY!",
			HORIZONTAL_ALIGNMENT_CENTER,
			pill_w,
			11,
			READY_GOLD
		)


func _draw_bar(
		at: Vector2,
		bar_size: Vector2,
		ratio: float,
		color: Color,
		left_text: String,
		right_text: String,
		font_size: int
) -> void:
	var track_rect := Rect2(at, bar_size)
	_canvas.draw_rect(track_rect, TRACK_BG)

	var clamped := clampf(ratio, 0.0, 1.0)
	var fill_w := bar_size.x * clamped
	if fill_w > 0.5:
		_canvas.draw_rect(Rect2(at, Vector2(fill_w, bar_size.y)), color)
		# Subtle top bevel sheen
		_canvas.draw_rect(
			Rect2(at, Vector2(fill_w, maxf(bar_size.y * 0.32, 2.0))),
			Color(1.0, 1.0, 1.0, 0.18)
		)

	_canvas.draw_rect(track_rect, TRACK_BORDER, false, 1.0)

	var font := ThemeDB.fallback_font
	var baseline_y := at.y + bar_size.y * 0.5 + float(font_size) * 0.36

	if right_text.is_empty():
		_canvas.draw_string(
			font,
			Vector2(at.x, baseline_y),
			left_text,
			HORIZONTAL_ALIGNMENT_CENTER,
			bar_size.x,
			font_size,
			Color(1.0, 1.0, 1.0, 0.96)
		)
	else:
		_canvas.draw_string(
			font,
			Vector2(at.x + 8.0, baseline_y),
			left_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			bar_size.x * 0.5,
			font_size,
			Color(1.0, 1.0, 1.0, 0.96)
		)
		_canvas.draw_string(
			font,
			Vector2(at.x, baseline_y),
			right_text,
			HORIZONTAL_ALIGNMENT_RIGHT,
			bar_size.x - 8.0,
			font_size,
			Color(1.0, 1.0, 1.0, 0.94)
		)


static func _get_passive_accent(passive_id: StringName) -> Color:
	match passive_id:
		&"frost_orbit":
			return Color(0.36, 0.82, 1.0, 1.0)
		&"burn_aura":
			return Color(1.0, 0.46, 0.18, 1.0)
	return Color(0.74, 0.64, 0.96, 1.0)


static func _get_finisher_accent(finisher_id: StringName) -> Color:
	match finisher_id:
		&"lightning_strike":
			return Color(0.42, 0.80, 1.0, 1.0)
		&"frost_nova":
			return Color(0.52, 0.92, 1.0, 1.0)
		&"flame_slam":
			return Color(1.0, 0.50, 0.16, 1.0)
		&"venom_rend":
			return Color(0.32, 0.94, 0.54, 1.0)
	return Color(0.88, 0.78, 0.56, 1.0)


static func _make_box_style(bg: Color, border: Color, border_width: int, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	return style
