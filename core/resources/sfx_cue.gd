class_name SfxCue
extends Resource

## Data-driven sound effect cue authored in `res://data/audio/cues/`.
## Supports multi-clip variation (non-repeating random), volume/pitch jitter,
## anti-spam cooldowns, per-cue voice caps, priority-based voice stealing,
## musical combo pitch ramping (e.g. XP gems), and 2D/3D spatial routing.
##
## To replace a placeholder sound with final audio, simply swap the files in
## `streams` (or overwrite the `.wav` under `res://assets/audio/`).

@export var id: StringName = &""
@export var streams: Array[AudioStream] = []
@export_enum("SFX", "UI", "Ambience", "Music", "Master") var bus: String = "SFX"
## When true, plays through the 3D positional pool when a world position is given.
@export var spatial: bool = false

@export_group("Mix & Pitch")
@export_range(-40.0, 12.0, 0.5) var volume_db: float = 0.0
@export_range(0.0, 12.0, 0.25) var volume_jitter_db: float = 0.6
@export_range(0.25, 4.0, 0.01) var pitch_scale: float = 1.0
@export_range(0.0, 0.5, 0.01) var pitch_jitter: float = 0.05

@export_group("Polyphony & Anti-Spam")
## Minimum real-time seconds between consecutive plays of this cue.
@export_range(0.0, 1.0, 0.005) var cooldown_sec: float = 0.025
## Maximum simultaneous voices allowed for this cue before stealing its oldest voice.
@export_range(1, 16) var max_voices: int = 4
## Higher priority voices resist stealing when the global voice pool is full (0..10).
@export_range(0, 10) var priority: int = 5

@export_group("Combo Pitch Ramp")
## Pitch multiplier added per rapid consecutive play (e.g. 0.045 for XP gems).
@export_range(0.0, 0.25, 0.005) var combo_pitch_step: float = 0.0
@export_range(1, 24) var combo_pitch_max_steps: int = 12
## Seconds of silence before the combo pitch ramp resets to 0.
@export_range(0.05, 3.0, 0.05) var combo_reset_sec: float = 0.55

@export_group("3D Spatial & Time Effects")
@export_range(1.0, 40.0, 0.5) var unit_size: float = 9.0
@export_range(5.0, 80.0, 1.0) var max_distance: float = 36.0
## Whether Bullet Time subtly dilates this cue's pitch. Keep false for UI & stings.
@export var affected_by_bullet_time: bool = true


func has_valid_streams() -> bool:
	for s in streams:
		if s != null:
			return true
	return false


## Picks a random valid stream, avoiding immediate repeats when multiple clips exist.
## Returns {"stream": AudioStream, "index": int}.
func pick_stream(last_index: int = -1, rng: RandomNumberGenerator = null) -> Dictionary:
	var valid_indices: Array[int] = []
	for i in streams.size():
		if streams[i] != null:
			valid_indices.append(i)
	if valid_indices.is_empty():
		return {"stream": null, "index": -1}
	if valid_indices.size() == 1:
		var only_idx := valid_indices[0]
		return {"stream": streams[only_idx], "index": only_idx}

	var candidates: Array[int] = valid_indices
	if last_index >= 0 and valid_indices.size() > 1:
		candidates = []
		for idx in valid_indices:
			if idx != last_index:
				candidates.append(idx)

	var pick_pos := rng.randi() % candidates.size() if rng != null else randi() % candidates.size()
	var chosen_idx := candidates[pick_pos]
	return {"stream": streams[chosen_idx], "index": chosen_idx}


func compute_volume_db(extra_db: float = 0.0, rng: RandomNumberGenerator = null) -> float:
	var jitter := 0.0
	if volume_jitter_db > 0.0:
		jitter = rng.randf_range(-volume_jitter_db, volume_jitter_db) if rng != null \
			else randf_range(-volume_jitter_db, volume_jitter_db)
	return volume_db + jitter + extra_db


func compute_pitch(combo_step: int = 0, pitch_mult: float = 1.0, rng: RandomNumberGenerator = null) -> float:
	var jitter := 0.0
	if pitch_jitter > 0.0:
		jitter = rng.randf_range(-pitch_jitter, pitch_jitter) if rng != null \
			else randf_range(-pitch_jitter, pitch_jitter)
	var step_bonus := float(clampi(combo_step, 0, combo_pitch_max_steps)) * combo_pitch_step
	return clampf((pitch_scale + jitter + step_bonus) * pitch_mult, 0.2, 4.0)
