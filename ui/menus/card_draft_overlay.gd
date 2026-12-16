class_name CardDraftOverlay
extends CanvasLayer

## Level-up card draft UI.
## Pauses the game when the player levels up, covers the screen with a
## semi-transparent luminous overlay, reveals up to `offer_count` (3) distinct
## cards with a light-sweep entrance animation, protects against accidental
## mid-combat clicks via a brief input lock while cards reveal, and provides
## drop-in audio hooks for SFX & card menu music.
##
## Rarity gradient accents:
##   - Normal:    Grey -> Blue
##   - Advanced:  Purple -> Black
##   - Legendary: Purple -> Gold
##   - Red:       Crimson -> Dark Blood (Game-Breaking section)

signal draft_opened(level: int, offered_cards: Array[CardData])
signal draft_input_unlocked
signal card_hovered(card: CardData)
signal card_chosen(card: CardData)
signal draft_closed

const BACKDROP_SHADER_PATH := "res://assets/shaders/card_draft_backdrop.gdshader"
const CARD_SHEEN_SHADER_PATH := "res://assets/shaders/card_light_sheen.gdshader"
const CARD_SIZE := Vector2(268, 378)
const CARD_ENTER_OFFSET_Y := 42.0
const CARD_HOVER_LIFT_Y := -8.0
const SFX_POOL_SIZE := 4

@export var offer_count: int = 3
@export var picks_per_level: int = 1
@export var allow_red_cards: bool = true

## Grace period (seconds) after opening during which mouse clicks and 1/2/3
## hotkeys are ignored so players in the heat of battle do not accidentally
## click a random card before realizing it is time to choose.
@export_range(0.0, 2.0, 0.05) var input_lock_duration: float = 0.50

@export_group("Audio")
@export var open_sfx: AudioStream
@export var card_reveal_sfx: AudioStream
@export var card_hover_sfx: AudioStream
@export var card_select_sfx: AudioStream
@export var menu_music: AudioStream
@export var menu_music_volume_db: float = -6.0
@export var sfx_volume_db: float = -3.0
@export var music_fade_in_sec: float = 0.35
@export var music_fade_out_sec: float = 0.25

var card_pool: CardPool
var _player: Player3D
var _experience: ExperienceComponent
var _loadout: CardLoadoutComponent

var _pending_levels: Array[int] = []
var _pending_infusions: Array[Dictionary] = []
var _pending_relic_offers: Array[Array] = []
var _draft_mode: StringName = &"level_up"
var _active_infusion_ability: StringName = &""
var _active_infusion_elements: Array[StringName] = []
var _active_relic_offer: Array[RelicData] = []
var _current_offer: Array[CardData] = []
var _picked_indices: Dictionary[int, bool] = {}
var _picks_remaining: int = 0
var _is_open: bool = false
var _input_lock_remaining: float = 0.0
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
var _anim_time: float = 0.0

var _backdrop_shader: Shader
var _card_sheen_shader: Shader
var _backdrop_material: ShaderMaterial

var _root: Control
var _backdrop: ColorRect
var _window_panel: PanelContainer
var _header_label: Label
var _subtitle_label: Label
var _header_accent: ColorRect
var _cards_row: HBoxContainer
var _card_slots: Array[Control] = []
var _card_buttons: Array[Button] = []
var _card_sheen_materials: Array[ShaderMaterial] = []
var _card_hover_tweens: Dictionary[int, Tween] = {}
var _active_tweens: Array[Tween] = []

var _music_player: AudioStreamPlayer
var _music_tween: Tween
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	if card_pool == null:
		card_pool = CardPool.create_default()
	_load_shaders()
	_setup_audio()
	_try_autoload_audio()
	_build_ui()
	_root.visible = false


func _exit_tree() -> void:
	_kill_active_tweens()
	_kill_music_tween()


func _process(delta: float) -> void:
	if not _is_open:
		return

	_anim_time += delta
	if _backdrop_material:
		_backdrop_material.set_shader_parameter(&"anim_time", _anim_time)
	for mat in _card_sheen_materials:
		if mat:
			mat.set_shader_parameter(&"anim_time", _anim_time)

	if _input_lock_remaining > 0.0:
		_input_lock_remaining = maxf(_input_lock_remaining - delta, 0.0)
		if _input_lock_remaining <= 0.0:
			_unlock_card_input()


func bind_player(target_player: Player3D) -> void:
	if _experience and _experience.leveled_up.is_connected(_on_player_leveled_up):
		_experience.leveled_up.disconnect(_on_player_leveled_up)
	if _loadout and _loadout.infusion_milestone_reached.is_connected(_on_infusion_milestone):
		_loadout.infusion_milestone_reached.disconnect(_on_infusion_milestone)

	_player = target_player
	_experience = target_player.experience if target_player else null
	_loadout = target_player.cards if target_player else null

	if _experience:
		_experience.leveled_up.connect(_on_player_leveled_up)
	if _loadout:
		_loadout.infusion_milestone_reached.connect(_on_infusion_milestone)


## Convenience hook for an AudioManager or level script to bind draft SFX/music at runtime.
func set_audio_streams(
		p_open_sfx: AudioStream = null,
		p_card_reveal_sfx: AudioStream = null,
		p_card_hover_sfx: AudioStream = null,
		p_card_select_sfx: AudioStream = null,
		p_menu_music: AudioStream = null
) -> void:
	if p_open_sfx != null:
		open_sfx = p_open_sfx
	if p_card_reveal_sfx != null:
		card_reveal_sfx = p_card_reveal_sfx
	if p_card_hover_sfx != null:
		card_hover_sfx = p_card_hover_sfx
	if p_card_select_sfx != null:
		card_select_sfx = p_card_select_sfx
	if p_menu_music != null:
		menu_music = p_menu_music


func is_draft_open() -> bool:
	return _is_open


func is_input_locked() -> bool:
	return _is_open and _input_lock_remaining > 0.0


## Opens a draft immediately for the given level (or queues it if one is already open).
func queue_level_up(new_level: int) -> void:
	_pending_levels.append(new_level)
	if not _is_open:
		_open_next_draft()


## Queues a Spell Brigade-style Milestone Elemental Infusion prompt for an Aux Weapon.
func queue_infusion_draft(ability_id: StringName, slot_index: int) -> void:
	_pending_infusions.append({"ability_id": ability_id, "slot": slot_index})
	if not _is_open:
		_open_next_draft()


## Queues a Megabonk-style 3-choice Dungeon Relic draft from a RelicShrine3D.
func queue_relic_draft(relics: Array[RelicData]) -> void:
	if relics.is_empty():
		return
	_pending_relic_offers.append(relics)
	if not _is_open:
		_open_next_draft()


func get_draft_mode() -> StringName:
	return _draft_mode


## Selects the card at `index`.
## Interactive UI handlers pass `respect_input_lock = true` so accidental clicks
## or key presses during the reveal animation are ignored; programmatic callers
## and headless tests can call `pick_card_at(index)` directly.
func pick_card_at(index: int, respect_input_lock: bool = false) -> bool:
	if not _is_open or index < 0 or index >= _current_offer.size():
		return false
	if respect_input_lock and is_input_locked():
		return false
	if _picked_indices.has(index):
		return false

	var card := _current_offer[index]
	_picked_indices[index] = true
	_picks_remaining -= 1

	if card_select_sfx != null:
		_play_sfx(card_select_sfx, 1.0)
	else:
		match card.rarity:
			CardData.Rarity.RED:
				AudioManager.play_ui_sfx(self, &"card_pick_red")
			CardData.Rarity.LEGENDARY, CardData.Rarity.ADVANCED:
				AudioManager.play_ui_sfx(self, &"card_pick_rare")
			_:
				AudioManager.play_ui_sfx(self, &"card_pick_normal")
	if _draft_mode == &"infusion":
		if _loadout and index < _active_infusion_elements.size():
			_loadout.add_ability_infusion(_active_infusion_ability, _active_infusion_elements[index])
	elif _draft_mode == &"relic":
		if _player and _player.relics and index < _active_relic_offer.size():
			_player.relics.add_relic(_active_relic_offer[index])
	else:
		if _loadout:
			_loadout.add_card(card)
	card_chosen.emit(card)

	if index < _card_buttons.size():
		var btn := _card_buttons[index]
		btn.disabled = true
		btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
				if not is_input_locked():
					pick_card_at(idx, true)


func _on_player_leveled_up(new_level: int) -> void:
	queue_level_up(new_level)


func _on_infusion_milestone(ability_id: StringName, slot_index: int) -> void:
	queue_infusion_draft(ability_id, slot_index)


func _open_next_draft() -> void:
	if _pending_infusions.is_empty() and _pending_relic_offers.is_empty() and _pending_levels.is_empty():
		return
	if card_pool == null:
		card_pool = CardPool.create_default()

	var lvl := 0
	var header_text := ""
	_active_infusion_ability = &""
	_active_infusion_elements.clear()
	_active_relic_offer.clear()

	if not _pending_infusions.is_empty():
		_draft_mode = &"infusion"
		var req: Dictionary = _pending_infusions.pop_front()
		_active_infusion_ability = req["ability_id"]
		var slot_idx: int = int(req.get("slot", 1))
		var existing: Array = _loadout.get_ability_infusions(_active_infusion_ability) if _loadout else []
		var elems: Array[StringName] = InfusionRegistry.ALL_ELEMENTS.duplicate()
		if card_pool.draft_rng:
			for i in range(elems.size() - 1, 0, -1):
				var j := card_pool.draft_rng.randi_range(0, i)
				var tmp: StringName = elems[i]
				elems[i] = elems[j]
				elems[j] = tmp
		else:
			elems.shuffle()
		_current_offer.clear()
		for i in mini(3, elems.size()):
			var el: StringName = elems[i]
			_active_infusion_elements.append(el)
			var preview := InfusionRegistry.preview_with(existing, el)
			var syn := CardData.new()
			syn.id = StringName("infuse_%s_%s" % [String(_active_infusion_ability), String(el)])
			syn.title = "%s (%s)" % [String(preview["name"]), String(el).capitalize()]
			syn.rarity = CardData.Rarity.LEGENDARY if (bool(preview["is_mastery"]) or bool(preview["is_compound"])) else CardData.Rarity.ADVANCED
			syn.description_override = String(preview["summary"])
			syn.flavor_text = "Infuses %s — Slot %d / 2" % [String(_active_infusion_ability).replace("_", " ").capitalize(), slot_idx]
			_current_offer.append(syn)
		header_text = "ELEMENTAL INFUSION  —  %s" % String(_active_infusion_ability).replace("_", " ").to_upper()
	elif not _pending_relic_offers.is_empty():
		_draft_mode = &"relic"
		var relics: Array = _pending_relic_offers.pop_front()
		_current_offer.clear()
		for r in relics:
			if r is RelicData:
				var rd := r as RelicData
				_active_relic_offer.append(rd)
				var syn := CardData.new()
				syn.id = rd.id
				syn.title = rd.title
				syn.rarity = CardData.Rarity.LEGENDARY
				syn.description_override = rd.description
				syn.flavor_text = "Dungeon Relic  •  Persists all run"
				_current_offer.append(syn)
		header_text = "RELIC SHRINE  —  CLAIM A RELIC"
	else:
		_draft_mode = &"level_up"
		lvl = _pending_levels.pop_front()
		var owned := _loadout.card_stacks if _loadout else {}
		var owned_passives := _loadout.passive_levels if _loadout else {}
		var owned_elements := _loadout.unlocked_elements if _loadout else {}
		var max_slots := _player.passives.max_slots if (_player and _player.passives) else 2
		var guarantee_passive := (lvl == 2 and owned_passives.is_empty())
		_current_offer = card_pool.roll_draft(
			maxi(offer_count, 1),
			owned,
			allow_red_cards,
			owned_passives,
			max_slots,
			guarantee_passive,
			owned_elements
		)
		header_text = "LEVEL UP!  —  LEVEL %d" % lvl

	if _current_offer.is_empty():
		if not _pending_infusions.is_empty() or not _pending_relic_offers.is_empty() or not _pending_levels.is_empty():
			_open_next_draft()
		return

	_kill_active_tweens()
	_picked_indices.clear()
	_picks_remaining = 1 if _draft_mode != &"level_up" else clampi(picks_per_level, 1, _current_offer.size())
	if not _is_open:
		_saved_mouse_mode = Input.mouse_mode
	_is_open = true
	_anim_time = 0.0
	_input_lock_remaining = maxf(input_lock_duration, 0.0)

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true

	_header_label.text = header_text
	_update_subtitle()
	_populate_cards()
	_root.visible = true

	_play_open_presentation()
	AudioManager.play_ui_sfx(self, &"level_up")
	if open_sfx != null:
		_play_sfx(open_sfx, 1.0)
	else:
		AudioManager.play_ui_sfx(self, &"card_draft_open")
	_start_menu_music()

	if _input_lock_remaining <= 0.0:
		_unlock_card_input()

	draft_opened.emit(lvl, _current_offer)


func _finish_current_draft() -> void:
	_kill_active_tweens()
	_is_open = false
	_input_lock_remaining = 0.0
	_current_offer.clear()
	_picked_indices.clear()
	_clear_card_buttons()

	if not _pending_infusions.is_empty() or not _pending_relic_offers.is_empty() or not _pending_levels.is_empty():
		_open_next_draft()
		return

	_root.visible = false
	get_tree().paused = false
	Input.mouse_mode = _saved_mouse_mode
	_stop_menu_music()
	draft_closed.emit()


func _update_subtitle() -> void:
	var count := _current_offer.size()
	if is_input_locked():
		_subtitle_label.text = "TIME TO CHOOSE  •  Revealing upgrades..."
		return
	if _picks_remaining <= 1:
		_subtitle_label.text = "Pick a card (%d offered)  •  Click or press 1-%d" % [count, count]
	else:
		_subtitle_label.text = "Pick %d more cards  •  Click or press 1-%d" % [_picks_remaining, count]


func _unlock_card_input() -> void:
	if not _is_open:
		return
	_update_subtitle()

	# Crisp subtitle pulse when controls become interactive
	var sub_tween := _make_tracked_tween()
	_subtitle_label.modulate = Color(1.25, 1.18, 0.92, 1.0)
	sub_tween.tween_property(_subtitle_label, ^"modulate", Color.WHITE, 0.24) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	for i in _card_buttons.size():
		if _picked_indices.has(i):
			continue
		var btn := _card_buttons[i]
		if is_instance_valid(btn) and not btn.disabled:
			# Enabling MOUSE_FILTER_STOP only after unlock ensures any mouse-down
			# held from combat before level-up cannot fire `pressed` on release.
			btn.mouse_filter = Control.MOUSE_FILTER_STOP
			btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		if i < _card_sheen_materials.size() and _card_sheen_materials[i] != null:
			var mat := _card_sheen_materials[i]
			var rim_tween := _make_tracked_tween()
			rim_tween.tween_method(
				func(v: float) -> void: mat.set_shader_parameter(&"rim_pulse", v),
				0.0,
				1.0,
				0.26
			).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	draft_input_unlocked.emit()


func _play_open_presentation() -> void:
	# Semi-transparent screen backdrop fade-in + expanding golden light burst
	if _backdrop_material:
		_backdrop_material.set_shader_parameter(&"open_progress", 0.0)
		_backdrop_material.set_shader_parameter(&"flash_progress", 0.0)
		_backdrop_material.set_shader_parameter(&"anim_time", 0.0)
		var bg_tween := _make_tracked_tween()
		bg_tween.tween_method(
			func(v: float) -> void: _backdrop_material.set_shader_parameter(&"open_progress", v),
			0.0,
			1.0,
			0.24
		).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		bg_tween.parallel().tween_method(
			func(v: float) -> void: _backdrop_material.set_shader_parameter(&"flash_progress", v),
			0.0,
			1.0,
			0.55
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		_backdrop.modulate.a = 0.0
		var fallback_bg := _make_tracked_tween()
		fallback_bg.tween_property(_backdrop, ^"modulate:a", 1.0, 0.24)

	# Translucent framed window pop-in
	_window_panel.modulate.a = 0.0
	_window_panel.scale = Vector2(0.95, 0.95)
	call_deferred(&"_sync_window_pivot")
	var win_tween := _make_tracked_tween()
	win_tween.tween_property(_window_panel, ^"modulate:a", 1.0, 0.22) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	win_tween.parallel().tween_property(_window_panel, ^"scale", Vector2.ONE, 0.28) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	# Header golden light bar sweep
	if is_instance_valid(_header_accent):
		_header_accent.scale = Vector2(0.05, 1.0)
		_header_accent.modulate = Color(1.4, 1.25, 0.85, 0.0)
		var bar_tween := _make_tracked_tween()
		bar_tween.tween_property(_header_accent, ^"scale:x", 1.0, 0.36) \
			.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		bar_tween.parallel().tween_property(_header_accent, ^"modulate", Color(1.0, 0.92, 0.65, 0.85), 0.30)


func _sync_window_pivot() -> void:
	if is_instance_valid(_window_panel):
		_window_panel.pivot_offset = _window_panel.size * 0.5


func _load_shaders() -> void:
	if ResourceLoader.exists(BACKDROP_SHADER_PATH):
		_backdrop_shader = load(BACKDROP_SHADER_PATH) as Shader
	if ResourceLoader.exists(CARD_SHEEN_SHADER_PATH):
		_card_sheen_shader = load(CARD_SHEEN_SHADER_PATH) as Shader


func _setup_audio() -> void:
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "DraftMusicPlayer"
	_music_player.process_mode = Node.PROCESS_MODE_ALWAYS
	_music_player.bus = &"Music" if AudioServer.get_bus_index(&"Music") >= 0 else &"Master"
	_music_player.volume_db = menu_music_volume_db
	add_child(_music_player)

	var ui_bus: StringName = &"UI" if AudioServer.get_bus_index(&"UI") >= 0 else &"Master"
	for i in SFX_POOL_SIZE:
		var player := AudioStreamPlayer.new()
		player.name = "DraftSfxPlayer_%d" % i
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		player.bus = ui_bus
		player.volume_db = sfx_volume_db
		add_child(player)
		_sfx_players.append(player)


func _try_autoload_audio() -> void:
	if menu_music == null:
		menu_music = _find_first_audio([
			"res://assets/audio/music/card_draft_music.ogg",
			"res://assets/audio/music/card_draft_music.wav",
			"res://assets/audio/music/card_draft_music.mp3",
			"res://assets/audio/music/card_menu_music.ogg",
			"res://assets/audio/music/card_menu_music.wav",
			"res://assets/audio/music/card_menu_music.mp3",
		])
	if open_sfx == null:
		open_sfx = _find_first_audio([
			"res://assets/audio/ui/card_draft_open.ogg",
			"res://assets/audio/ui/card_draft_open.mp3",
		])
	if card_reveal_sfx == null:
		card_reveal_sfx = _find_first_audio([
			"res://assets/audio/ui/card_reveal.wav",
			"res://assets/audio/ui/card_reveal.ogg",
			"res://assets/audio/ui/card_reveal.mp3",
		])
	if card_hover_sfx == null:
		card_hover_sfx = _find_first_audio([
			"res://assets/audio/ui/card_hover.wav",
			"res://assets/audio/ui/card_hover.ogg",
			"res://assets/audio/ui/card_hover.mp3",
		])
	if card_select_sfx == null:
		card_select_sfx = _find_first_audio([
			"res://assets/audio/ui/card_select.wav",
			"res://assets/audio/ui/card_select.ogg",
			"res://assets/audio/ui/card_select.mp3",
		])


static func _find_first_audio(paths: Array[String]) -> AudioStream:
	for path in paths:
		if ResourceLoader.exists(path):
			var stream := load(path) as AudioStream
			if stream != null:
				return stream
	return null


func _play_sfx(stream: AudioStream, pitch_scale: float = 1.0) -> void:
	if stream == null or _sfx_players.is_empty():
		return
	var player := _sfx_players[_sfx_cursor % _sfx_players.size()]
	_sfx_cursor += 1
	player.stream = stream
	player.volume_db = sfx_volume_db
	player.pitch_scale = pitch_scale
	player.play()


func _start_menu_music() -> void:
	if menu_music == null or _music_player == null:
		return
	_kill_music_tween()
	if _music_player.stream != menu_music or not _music_player.playing:
		_music_player.stream = menu_music
		_music_player.volume_db = -36.0 if music_fade_in_sec > 0.0 else menu_music_volume_db
		_music_player.play()
	if music_fade_in_sec > 0.0:
		_music_tween = create_tween()
		_music_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_music_tween.tween_property(_music_player, ^"volume_db", menu_music_volume_db, music_fade_in_sec) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _stop_menu_music() -> void:
	if _music_player == null or not _music_player.playing:
		return
	_kill_music_tween()
	if music_fade_out_sec > 0.0 and is_inside_tree():
		_music_tween = create_tween()
		_music_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_music_tween.tween_property(_music_player, ^"volume_db", -40.0, music_fade_out_sec) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_music_tween.tween_callback(_music_player.stop)
	else:
		_music_player.stop()


func _kill_music_tween() -> void:
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = null


func _make_tracked_tween() -> Tween:
	var t := create_tween()
	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_active_tweens.append(t)
	return t


func _kill_active_tweens() -> void:
	for t in _active_tweens:
		if t != null and t.is_valid():
			t.kill()
	_active_tweens.clear()
	for idx in _card_hover_tweens.keys():
		var ht: Tween = _card_hover_tweens[idx]
		if ht != null and ht.is_valid():
			ht.kill()
	_card_hover_tweens.clear()


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "DraftRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	_backdrop = ColorRect.new()
	_backdrop.name = "SemiTransparentBackdrop"
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.03, 0.025, 0.07, 0.72)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	if _backdrop_shader != null:
		_backdrop_material = ShaderMaterial.new()
		_backdrop_material.shader = _backdrop_shader
		_backdrop.material = _backdrop_material
	_root.add_child(_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	# Semi-transparent glass-like window framing the card selection deck
	_window_panel = PanelContainer.new()
	_window_panel.name = "DraftWindowPanel"
	_window_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var win_style := StyleBoxFlat.new()
	win_style.bg_color = Color(0.05, 0.04, 0.09, 0.58)
	win_style.border_color = Color(0.95, 0.85, 0.56, 0.34)
	win_style.set_border_width_all(2)
	win_style.set_corner_radius_all(20)
	win_style.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	win_style.shadow_size = 28
	_window_panel.add_theme_stylebox_override("panel", win_style)
	center.add_child(_window_panel)

	var win_margin := MarginContainer.new()
	win_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	win_margin.add_theme_constant_override("margin_left", 36)
	win_margin.add_theme_constant_override("margin_right", 36)
	win_margin.add_theme_constant_override("margin_top", 26)
	win_margin.add_theme_constant_override("margin_bottom", 30)
	_window_panel.add_child(win_margin)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 14)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	win_margin.add_child(vbox)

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
	sub_settings.font_color = Color(0.86, 0.86, 0.94, 0.94)
	sub_settings.outline_size = 4
	sub_settings.outline_color = Color(0.04, 0.02, 0.06, 0.9)
	_subtitle_label.label_settings = sub_settings
	vbox.add_child(_subtitle_label)

	var accent_center := CenterContainer.new()
	accent_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(accent_center)

	_header_accent = ColorRect.new()
	_header_accent.custom_minimum_size = Vector2(360, 2)
	_header_accent.pivot_offset = Vector2(180, 1)
	_header_accent.color = Color(1.0, 0.90, 0.62, 0.85)
	_header_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	accent_center.add_child(_header_accent)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(spacer)

	_cards_row = HBoxContainer.new()
	_cards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards_row.add_theme_constant_override("separation", 26)
	_cards_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_cards_row)


func _clear_card_buttons() -> void:
	for slot in _card_slots:
		if is_instance_valid(slot):
			slot.queue_free()
	_card_slots.clear()
	_card_buttons.clear()
	_card_sheen_materials.clear()


func _populate_cards() -> void:
	_clear_card_buttons()
	for i in _current_offer.size():
		var card := _current_offer[i]
		var slot := Control.new()
		slot.custom_minimum_size = CARD_SIZE
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cards_row.add_child(slot)
		_card_slots.append(slot)

		var sheen_mat: ShaderMaterial = null
		if _card_sheen_shader != null:
			sheen_mat = ShaderMaterial.new()
			sheen_mat.shader = _card_sheen_shader
			sheen_mat.set_shader_parameter(&"glow_color", _get_card_light_color(card))
			sheen_mat.set_shader_parameter(&"sweep_pos", -0.65)
			sheen_mat.set_shader_parameter(&"sweep_strength", 0.0)
			sheen_mat.set_shader_parameter(&"reveal_flash", 0.0)
			sheen_mat.set_shader_parameter(&"rim_pulse", 0.0)
			sheen_mat.set_shader_parameter(&"anim_time", 0.0)
		_card_sheen_materials.append(sheen_mat)

		var btn := _create_card_button(card, i, sheen_mat)
		slot.add_child(btn)
		_card_buttons.append(btn)

		# Staggered rise-up entrance with light flash & diagonal sheen sweep
		var delay := 0.07 + i * 0.09
		btn.position = Vector2(0.0, CARD_ENTER_OFFSET_Y)
		btn.scale = Vector2(0.84, 0.84)
		btn.modulate.a = 0.0

		var enter_tween := _make_tracked_tween()
		enter_tween.tween_interval(delay)
		enter_tween.tween_callback(func() -> void:
			if card_reveal_sfx != null:
				_play_sfx(card_reveal_sfx, 1.0 + i * 0.07)
			else:
				AudioManager.play_ui_sfx(self, &"ui_hover", {"pitch_scale": 0.92 + i * 0.08, "ignore_cooldown": true})
		)
		enter_tween.tween_property(btn, ^"position:y", 0.0, 0.28) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		enter_tween.parallel().tween_property(btn, ^"scale", Vector2.ONE, 0.26) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		enter_tween.parallel().tween_property(btn, ^"modulate:a", 1.0, 0.18) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

		if sheen_mat != null:
			var light_tween := _make_tracked_tween()
			light_tween.tween_interval(delay + 0.06)
			light_tween.tween_callback(func() -> void:
				sheen_mat.set_shader_parameter(&"sweep_strength", 1.15)
				sheen_mat.set_shader_parameter(&"reveal_flash", 0.88)
			)
			light_tween.tween_method(
				func(v: float) -> void: sheen_mat.set_shader_parameter(&"sweep_pos", v),
				-0.55,
				1.65,
				0.42
			).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
			light_tween.parallel().tween_method(
				func(v: float) -> void: sheen_mat.set_shader_parameter(&"reveal_flash", v),
				0.88,
				0.0,
				0.38
			).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			light_tween.tween_callback(func() -> void:
				sheen_mat.set_shader_parameter(&"sweep_strength", 0.0)
			)


func _create_card_button(card: CardData, index: int, sheen_mat: ShaderMaterial) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = CARD_SIZE
	btn.size = CARD_SIZE
	btn.pivot_offset = CARD_SIZE * 0.5
	btn.focus_mode = Control.FOCUS_NONE
	btn.clip_contents = true
	# Start ignoring mouse input until input_lock_duration completes so mid-combat
	# clicks or held buttons cannot accidentally pick a card.
	var locked := is_input_locked()
	btn.mouse_filter = Control.MOUSE_FILTER_IGNORE if locked else Control.MOUSE_FILTER_STOP
	btn.mouse_default_cursor_shape = Control.CURSOR_ARROW if locked else Control.CURSOR_POINTING_HAND

	var border_col := card.get_border_color()
	var normal_style := _make_card_style(Color(0.08, 0.08, 0.11, 0.96), border_col, 2)
	var hover_style := _make_card_style(Color(0.11, 0.11, 0.17, 0.98), border_col.lightened(0.28), 3)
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

	# Animated light sheen / ready-rim overlay clipped to card bounds
	if sheen_mat != null:
		var sheen_rect := ColorRect.new()
		sheen_rect.name = "LightSheen"
		sheen_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		sheen_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sheen_rect.material = sheen_mat
		btn.add_child(sheen_rect)

	# Hover lift + light sweep feedback + click handler
	btn.mouse_entered.connect(func() -> void:
		if btn.disabled or is_input_locked():
			return
		_on_card_hovered(index, btn, card, sheen_mat)
	)
	btn.mouse_exited.connect(func() -> void:
		if not is_instance_valid(btn):
			return
		_on_card_unhovered(index, btn, sheen_mat)
	)
	btn.pressed.connect(func() -> void:
		pick_card_at(index, true)
	)

	return btn


func _on_card_hovered(index: int, btn: Button, card: CardData, sheen_mat: ShaderMaterial) -> void:
	if _card_hover_tweens.has(index):
		var prev: Tween = _card_hover_tweens[index]
		if prev != null and prev.is_valid():
			prev.kill()

	var t := create_tween()
	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	t.tween_property(btn, ^"scale", Vector2(1.05, 1.05), 0.12) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(btn, ^"position:y", CARD_HOVER_LIFT_Y, 0.12) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	if sheen_mat != null:
		sheen_mat.set_shader_parameter(&"sweep_strength", 0.90)
		sheen_mat.set_shader_parameter(&"rim_pulse", 1.35)
		t.parallel().tween_method(
			func(v: float) -> void: sheen_mat.set_shader_parameter(&"sweep_pos", v),
			-0.45,
			1.55,
			0.34
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		t.tween_callback(func() -> void:
			sheen_mat.set_shader_parameter(&"sweep_strength", 0.0)
		)

	_card_hover_tweens[index] = t
	if card_hover_sfx != null:
		_play_sfx(card_hover_sfx, 1.0)
	else:
		AudioManager.play_ui_sfx(self, &"ui_hover")
	card_hovered.emit(card)


func _on_card_unhovered(index: int, btn: Button, sheen_mat: ShaderMaterial) -> void:
	if _card_hover_tweens.has(index):
		var prev: Tween = _card_hover_tweens[index]
		if prev != null and prev.is_valid():
			prev.kill()

	var t := create_tween()
	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	t.tween_property(btn, ^"scale", Vector2.ONE, 0.12) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(btn, ^"position:y", 0.0, 0.12) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if sheen_mat != null:
		sheen_mat.set_shader_parameter(&"rim_pulse", 0.0 if is_input_locked() else 1.0)
	_card_hover_tweens[index] = t


static func _get_card_light_color(card: CardData) -> Color:
	match card.rarity:
		CardData.Rarity.NORMAL:
			return Color(0.68, 0.88, 1.0, 1.0)
		CardData.Rarity.ADVANCED:
			return Color(0.84, 0.56, 1.0, 1.0)
		CardData.Rarity.LEGENDARY:
			return Color(1.0, 0.86, 0.42, 1.0)
		CardData.Rarity.RED:
			return Color(1.0, 0.34, 0.38, 1.0)
	return Color(0.90, 0.94, 1.0, 1.0)


static func _make_card_style(bg: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(12)
	style.shadow_color = Color(border.r, border.g, border.b, 0.30)
	style.shadow_size = 12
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
