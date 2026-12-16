class_name AudioManager
extends Node

## Global Autoload (`Audio`). Hybrid 2D + 3D pooled sound effect manager for
## Chud Survivor with:
##  - Pre-allocated 2D & 3D voice pools (zero runtime node allocation churn)
##  - Per-cue cooldown anti-spam (real wall-clock time, immune to hit-stop)
##  - Per-cue max_voices enforcement + priority-aware voice stealing
##  - Musical combo pitch ramping (e.g. rapid XP crystal pickups)
##  - Bullet Time audio modulation (SFX bus low-pass sweep + pitch dilation)
##  - Audio bus volume / mute persistence (`user://audio_settings.cfg`)

signal cue_played(cue_id: StringName, player: Node)
signal bus_volume_changed(bus_name: String, linear_volume: float)

const POOL_2D_SIZE := 20
const POOL_3D_SIZE := 28
const SETTINGS_PATH := "user://audio_settings.cfg"
const DEFAULT_LIBRARY_PATH := "res://data/audio/sfx_library.tres"
const MANAGED_BUSES: Array[String] = ["Master", "SFX", "UI", "Ambience", "Music"]

const BULLET_TIME_CUTOFF_NORMAL := 20500.0
const BULLET_TIME_CUTOFF_ACTIVE := 1050.0
const BULLET_TIME_PITCH_SCALE := 0.84
const BULLET_TIME_BLEND_SPEED := 11.0

static var _instance: AudioManager

@export var library: SfxLibrary

var _pool_2d: Array[AudioStreamPlayer] = []
var _pool_3d: Array[AudioStreamPlayer3D] = []
## Voice metadata keyed by Node instance_id:
## {cue_id, priority, start_usec, base_pitch, bullet_time_affected}
var _voice_meta: Dictionary[int, Dictionary] = {}

var _last_play_usec: Dictionary[StringName, int] = {}
var _last_stream_idx: Dictionary[StringName, int] = {}
var _combo_state: Dictionary[StringName, Dictionary] = {}

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _bus_volumes: Dictionary[String, float] = {
	"Master": 0.85,
	"SFX": 0.90,
	"UI": 0.85,
	"Ambience": 0.75,
	"Music": 0.75,
}
var _bus_muted: Dictionary[String, bool] = {}

var _bullet_time_target: float = 0.0
var _bullet_time_blend: float = 0.0
var _last_tick_usec: int = 0
var _sfx_bus_idx: int = -1
var _sfx_lowpass: AudioEffectLowPassFilter = null
var _sfx_lowpass_effect_idx: int = -1


static func get_service(from: Node = null) -> AudioManager:
	if is_instance_valid(_instance):
		return _instance
	if from != null and from.is_inside_tree():
		var existing := from.get_tree().root.get_node_or_null(^"Audio")
		if existing is AudioManager:
			_instance = existing as AudioManager
			return _instance
		var created := AudioManager.new()
		created.name = &"Audio"
		from.get_tree().root.add_child(created)
		_instance = created
		return _instance
	return null


## Convenience static helpers for 1-line gameplay/UI calls.
static func play_sfx(from: Node, cue_id: StringName, opts: Dictionary = {}) -> Node:
	var svc := get_service(from)
	return svc.play(cue_id, opts) if svc != null else null


static func play_sfx_at(from: Node, cue_id: StringName, world_pos: Vector3, opts: Dictionary = {}) -> AudioStreamPlayer3D:
	var svc := get_service(from)
	return svc.play_at(cue_id, world_pos, opts) if svc != null else null


static func play_ui_sfx(from: Node, cue_id: StringName, opts: Dictionary = {}) -> AudioStreamPlayer:
	var svc := get_service(from)
	return svc.play_ui(cue_id, opts) if svc != null else null


func _ready() -> void:
	_instance = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_last_tick_usec = Time.get_ticks_usec()
	_init_library()
	_init_pools()
	_cache_bus_effects()
	load_settings()
	_apply_all_bus_volumes()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var real_dt := clampf(float(now - _last_tick_usec) / 1_000_000.0, 0.0, 0.1)
	_last_tick_usec = now

	if not is_equal_approx(_bullet_time_blend, _bullet_time_target):
		var alpha := 1.0 - exp(-BULLET_TIME_BLEND_SPEED * real_dt)
		_bullet_time_blend = lerpf(_bullet_time_blend, _bullet_time_target, alpha)
		if absf(_bullet_time_blend - _bullet_time_target) < 0.005:
			_bullet_time_blend = _bullet_time_target
		_apply_bullet_time_dsp()


func _init_library() -> void:
	if library == null and ResourceLoader.exists(DEFAULT_LIBRARY_PATH):
		var loaded := ResourceLoader.load(DEFAULT_LIBRARY_PATH)
		if loaded is SfxLibrary:
			library = loaded as SfxLibrary
	if library == null:
		library = SfxLibrary.create_default()
	else:
		# Also pick up any newly dropped `.tres` cues in `res://data/audio/cues/`.
		library.load_from_directory()


func _init_pools() -> void:
	var pool_2d_root := Node.new()
	pool_2d_root.name = &"Pool2D"
	add_child(pool_2d_root)
	for i in POOL_2D_SIZE:
		var p := AudioStreamPlayer.new()
		p.name = &"Voice2D_%02d" % i
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		p.bus = &"SFX"
		pool_2d_root.add_child(p)
		_pool_2d.append(p)

	var pool_3d_root := Node3D.new()
	pool_3d_root.name = &"Pool3D"
	add_child(pool_3d_root)
	for i in POOL_3D_SIZE:
		var p3 := AudioStreamPlayer3D.new()
		p3.name = &"Voice3D_%02d" % i
		p3.process_mode = Node.PROCESS_MODE_PAUSABLE
		p3.bus = &"SFX"
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p3.panning_strength = 0.85
		p3.unit_size = 9.0
		p3.max_distance = 36.0
		pool_3d_root.add_child(p3)
		_pool_3d.append(p3)


func _cache_bus_effects() -> void:
	_sfx_bus_idx = AudioServer.get_bus_index(&"SFX")
	_sfx_lowpass = null
	_sfx_lowpass_effect_idx = -1
	if _sfx_bus_idx < 0:
		return
	var count := AudioServer.get_bus_effect_count(_sfx_bus_idx)
	for i in count:
		var fx := AudioServer.get_bus_effect(_sfx_bus_idx, i)
		if fx is AudioEffectLowPassFilter:
			_sfx_lowpass = fx as AudioEffectLowPassFilter
			_sfx_lowpass_effect_idx = i
			AudioServer.set_bus_effect_enabled(_sfx_bus_idx, i, false)
			return


## Play a registered cue by ID. Auto-routes to 3D if `cue.spatial` and `opts`
## provides `"position"` (Vector3), otherwise plays 2D.
## Supported `opts` keys:
##   - "position": Vector3
##   - "volume_db": float (additive offset)
##   - "pitch_scale": float (multiplicative factor)
##   - "bus": String (bus override)
##   - "ignore_cooldown": bool
func play(cue_id: StringName, opts: Dictionary = {}) -> Node:
	if cue_id.is_empty() or library == null:
		return null
	var cue := library.get_cue(cue_id)
	if cue == null:
		return null
	return play_cue(cue, opts)


func play_at(cue_id: StringName, world_pos: Vector3, opts: Dictionary = {}) -> AudioStreamPlayer3D:
	var merged := opts.duplicate()
	merged["position"] = world_pos
	merged["force_3d"] = true
	var res := play(cue_id, merged)
	return res as AudioStreamPlayer3D if res is AudioStreamPlayer3D else null


func play_ui(cue_id: StringName, opts: Dictionary = {}) -> AudioStreamPlayer:
	var merged := opts.duplicate()
	merged["force_2d"] = true
	if not merged.has("bus"):
		merged["bus"] = "UI"
	var res := play(cue_id, merged)
	return res as AudioStreamPlayer if res is AudioStreamPlayer else null


func play_cue(cue: SfxCue, opts: Dictionary = {}) -> Node:
	if cue == null or not cue.has_valid_streams():
		return null

	var cue_id := cue.id
	var now_usec := Time.get_ticks_usec()

	# Anti-spam cooldown gate (real wall-clock time).
	var ignore_cd := bool(opts.get("ignore_cooldown", false))
	if not ignore_cd and cue.cooldown_sec > 0.0 and not cue_id.is_empty():
		var last := int(_last_play_usec.get(cue_id, 0))
		if now_usec - last < int(cue.cooldown_sec * 1_000_000.0):
			return null

	# Pick stream without immediate repeat.
	var prev_idx := int(_last_stream_idx.get(cue_id, -1))
	var picked := cue.pick_stream(prev_idx, _rng)
	var stream := picked.get("stream", null) as AudioStream
	if stream == null:
		return null
	if not cue_id.is_empty():
		_last_stream_idx[cue_id] = int(picked.get("index", -1))
		_last_play_usec[cue_id] = now_usec

	# Combo pitch ramp tracking (e.g. rapid XP crystal pickups).
	var combo_step := 0
	if cue.combo_pitch_step > 0.0 and not cue_id.is_empty():
		var cstate: Dictionary = _combo_state.get(cue_id, {})
		var prev_combo_usec := int(cstate.get("usec", 0))
		var reset_usec := int(cue.combo_reset_sec * 1_000_000.0)
		if prev_combo_usec > 0 and (now_usec - prev_combo_usec) <= reset_usec:
			combo_step = mini(int(cstate.get("step", 0)) + 1, cue.combo_pitch_max_steps)
		else:
			combo_step = 0
		_combo_state[cue_id] = {"step": combo_step, "usec": now_usec}

	var extra_db := float(opts.get("volume_db", 0.0))
	var pitch_mult := float(opts.get("pitch_scale", 1.0))
	var final_db := cue.compute_volume_db(extra_db, _rng)
	var base_pitch := cue.compute_pitch(combo_step, pitch_mult, _rng)
	var final_pitch := _apply_bt_pitch(base_pitch, cue.affected_by_bullet_time)
	var bus_name := _resolve_bus(String(opts.get("bus", cue.bus)))

	var force_2d := bool(opts.get("force_2d", false))
	var force_3d := bool(opts.get("force_3d", false))
	var has_pos := opts.has("position") and opts["position"] is Vector3
	var use_3d := (not force_2d) and (force_3d or (cue.spatial and has_pos))

	# Enforce per-cue max_voices across active players.
	_enforce_cue_voice_cap(cue_id, cue.max_voices)

	if use_3d:
		var p3 := _acquire_voice_3d(cue.priority)
		if p3 == null:
			return null
		p3.stop()
		p3.stream = stream
		p3.bus = StringName(bus_name)
		p3.volume_db = final_db
		p3.pitch_scale = final_pitch
		p3.unit_size = cue.unit_size
		p3.max_distance = cue.max_distance
		p3.global_position = opts["position"] as Vector3 if has_pos else Vector3.ZERO
		p3.play()
		_voice_meta[p3.get_instance_id()] = {
			"cue_id": cue_id,
			"priority": cue.priority,
			"start_usec": now_usec,
			"base_pitch": base_pitch,
			"bullet_time_affected": cue.affected_by_bullet_time,
		}
		cue_played.emit(cue_id, p3)
		return p3
	else:
		var p2 := _acquire_voice_2d(cue.priority)
		if p2 == null:
			return null
		p2.stop()
		p2.stream = stream
		p2.bus = StringName(bus_name)
		p2.volume_db = final_db
		p2.pitch_scale = final_pitch
		p2.play()
		_voice_meta[p2.get_instance_id()] = {
			"cue_id": cue_id,
			"priority": cue.priority,
			"start_usec": now_usec,
			"base_pitch": base_pitch,
			"bullet_time_affected": cue.affected_by_bullet_time,
		}
		cue_played.emit(cue_id, p2)
		return p2


func stop_cue(cue_id: StringName) -> void:
	for p2 in _pool_2d:
		if p2.playing:
			var meta: Dictionary = _voice_meta.get(p2.get_instance_id(), {})
			if meta.get("cue_id", &"") == cue_id:
				p2.stop()
	for p3 in _pool_3d:
		if p3.playing:
			var meta: Dictionary = _voice_meta.get(p3.get_instance_id(), {})
			if meta.get("cue_id", &"") == cue_id:
				p3.stop()


func stop_all() -> void:
	for p2 in _pool_2d:
		p2.stop()
	for p3 in _pool_3d:
		p3.stop()


func reset_combo(cue_id: StringName) -> void:
	_combo_state.erase(cue_id)


func reset_cooldowns() -> void:
	_last_play_usec.clear()
	_combo_state.clear()


func has_cue(cue_id: StringName) -> bool:
	return library != null and library.has_cue(cue_id)


func get_registered_cue_ids() -> Array[StringName]:
	return library.get_all_ids() if library != null else []


func get_active_2d_count() -> int:
	var n := 0
	for p in _pool_2d:
		if p.playing:
			n += 1
	return n


func get_active_3d_count() -> int:
	var n := 0
	for p in _pool_3d:
		if p.playing:
			n += 1
	return n


func get_active_voice_count() -> int:
	return get_active_2d_count() + get_active_3d_count()


## Smoothly engages or releases the Bullet Time low-pass filter & pitch dilation.
func set_bullet_time_active(active: bool) -> void:
	_bullet_time_target = 1.0 if active else 0.0
	if active and _sfx_bus_idx >= 0 and _sfx_lowpass_effect_idx >= 0:
		AudioServer.set_bus_effect_enabled(_sfx_bus_idx, _sfx_lowpass_effect_idx, true)
	# Apply an immediate small step so headless/same-frame transitions update DSP state.
	_bullet_time_blend = lerpf(_bullet_time_blend, _bullet_time_target, 0.35)
	_apply_bullet_time_dsp()


func is_bullet_time_audio_active() -> bool:
	return _bullet_time_target > 0.5


func get_sfx_lowpass_cutoff() -> float:
	if _sfx_lowpass != null:
		return _sfx_lowpass.cutoff_hz
	return BULLET_TIME_CUTOFF_NORMAL


## Linear volume in [0.0, 1.0]. Setting <= 0.001 mutes cleanly.
func set_bus_volume(bus_name: String, linear: float, persist: bool = false) -> void:
	var clamped := clampf(linear, 0.0, 1.0)
	_bus_volumes[bus_name] = clamped
	_apply_bus_volume(bus_name)
	bus_volume_changed.emit(bus_name, clamped)
	if persist:
		save_settings()


func get_bus_volume(bus_name: String) -> float:
	return float(_bus_volumes.get(bus_name, 1.0))


func set_bus_muted(bus_name: String, muted: bool, persist: bool = false) -> void:
	_bus_muted[bus_name] = muted
	_apply_bus_volume(bus_name)
	if persist:
		save_settings()


func is_bus_muted(bus_name: String) -> bool:
	return bool(_bus_muted.get(bus_name, false))


func save_settings(path: String = SETTINGS_PATH) -> Error:
	var cfg := ConfigFile.new()
	for bus_name in MANAGED_BUSES:
		cfg.set_value("volumes", bus_name, get_bus_volume(bus_name))
		cfg.set_value("muted", bus_name, is_bus_muted(bus_name))
	return cfg.save(path)


func load_settings(path: String = SETTINGS_PATH) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	for bus_name in MANAGED_BUSES:
		if cfg.has_section_key("volumes", bus_name):
			_bus_volumes[bus_name] = clampf(float(cfg.get_value("volumes", bus_name, 0.85)), 0.0, 1.0)
		if cfg.has_section_key("muted", bus_name):
			_bus_muted[bus_name] = bool(cfg.get_value("muted", bus_name, false))
	_apply_all_bus_volumes()


func _apply_all_bus_volumes() -> void:
	for bus_name in MANAGED_BUSES:
		_apply_bus_volume(bus_name)


func _apply_bus_volume(bus_name: String) -> void:
	var idx := AudioServer.get_bus_index(StringName(bus_name))
	if idx < 0:
		return
	var linear := get_bus_volume(bus_name)
	var muted := is_bus_muted(bus_name) or linear <= 0.001
	AudioServer.set_bus_mute(idx, muted)
	if not muted:
		AudioServer.set_bus_volume_db(idx, linear_to_db(linear))


func _apply_bullet_time_dsp() -> void:
	if _sfx_lowpass != null and _sfx_bus_idx >= 0 and _sfx_lowpass_effect_idx >= 0:
		# Logarithmic sweep feels natural to human hearing.
		var t := clampf(_bullet_time_blend, 0.0, 1.0)
		var log_min := log(BULLET_TIME_CUTOFF_ACTIVE)
		var log_max := log(BULLET_TIME_CUTOFF_NORMAL)
		_sfx_lowpass.cutoff_hz = exp(lerpf(log_max, log_min, t))
		AudioServer.set_bus_effect_enabled(_sfx_bus_idx, _sfx_lowpass_effect_idx, t > 0.01)

	# Smoothly modulate currently playing Bullet-Time-affected voices.
	for p2 in _pool_2d:
		if p2.playing:
			var meta: Dictionary = _voice_meta.get(p2.get_instance_id(), {})
			if bool(meta.get("bullet_time_affected", false)):
				p2.pitch_scale = _apply_bt_pitch(float(meta.get("base_pitch", 1.0)), true)
	for p3 in _pool_3d:
		if p3.playing:
			var meta: Dictionary = _voice_meta.get(p3.get_instance_id(), {})
			if bool(meta.get("bullet_time_affected", false)):
				p3.pitch_scale = _apply_bt_pitch(float(meta.get("base_pitch", 1.0)), true)


func _apply_bt_pitch(base_pitch: float, affected: bool) -> float:
	if not affected or _bullet_time_blend <= 0.001:
		return base_pitch
	var scale := lerpf(1.0, BULLET_TIME_PITCH_SCALE, clampf(_bullet_time_blend, 0.0, 1.0))
	return clampf(base_pitch * scale, 0.2, 4.0)


func _resolve_bus(bus_name: String) -> String:
	if AudioServer.get_bus_index(StringName(bus_name)) >= 0:
		return bus_name
	return "Master"


func _enforce_cue_voice_cap(cue_id: StringName, max_voices: int) -> void:
	if cue_id.is_empty() or max_voices <= 0:
		return
	var matching: Array[Dictionary] = []
	for p2 in _pool_2d:
		if p2.playing:
			var m: Dictionary = _voice_meta.get(p2.get_instance_id(), {})
			if m.get("cue_id", &"") == cue_id:
				matching.append({"player": p2, "start_usec": int(m.get("start_usec", 0))})
	for p3 in _pool_3d:
		if p3.playing:
			var m: Dictionary = _voice_meta.get(p3.get_instance_id(), {})
			if m.get("cue_id", &"") == cue_id:
				matching.append({"player": p3, "start_usec": int(m.get("start_usec", 0))})

	if matching.size() < max_voices:
		return
	matching.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["start_usec"]) < int(b["start_usec"])
	)
	var to_stop := matching.size() - max_voices + 1
	for i in mini(to_stop, matching.size()):
		var victim: Node = matching[i]["player"]
		if victim.has_method(&"stop"):
			victim.call(&"stop")


func _acquire_voice_2d(incoming_priority: int) -> AudioStreamPlayer:
	for p in _pool_2d:
		if not p.playing:
			return p
	var best: AudioStreamPlayer = null
	var best_prio := 999
	var oldest_usec := 9223372036854775807
	for p in _pool_2d:
		var m: Dictionary = _voice_meta.get(p.get_instance_id(), {})
		var prio := int(m.get("priority", 5))
		var start := int(m.get("start_usec", 0))
		if prio < best_prio or (prio == best_prio and start < oldest_usec):
			best_prio = prio
			oldest_usec = start
			best = p
	if best != null and best_prio <= incoming_priority:
		return best
	return null


func _acquire_voice_3d(incoming_priority: int) -> AudioStreamPlayer3D:
	for p in _pool_3d:
		if not p.playing:
			return p
	var best: AudioStreamPlayer3D = null
	var best_prio := 999
	var oldest_usec := 9223372036854775807
	for p in _pool_3d:
		var m: Dictionary = _voice_meta.get(p.get_instance_id(), {})
		var prio := int(m.get("priority", 5))
		var start := int(m.get("start_usec", 0))
		if prio < best_prio or (prio == best_prio and start < oldest_usec):
			best_prio = prio
			oldest_usec = start
			best = p
	if best != null and best_prio <= incoming_priority:
		return best
	return null
