class_name AttackData
extends Resource

## One step of a weapon combo, timed in frames at FPS (60/s):
##   startup -> active -> recovery
## Hitbox is live during active only. From chain_frame a buffered attack or
## movement takes over; from cancel_frame a dodge, sword dash or block cancels.

const FPS := 60.0

enum AnimationFit {
	SPEED,
	CONTACT,
	WHOLE_ATTACK,
}

@export var animation: StringName
@export var recovery_animation: StringName
@export var damage_multiplier: float = 1.0
## Forward lunge speed (m/s) held through startup + active.
@export var movement_force: float = 1.6

@export_group("Frame Data")
@export var startup_frames: int = 6
@export var active_frames: int = 6
@export var recovery_frames: int = 15
@export var chain_frame: int = -1
@export var cancel_frame: int = -1
## When true, Shift-Dodge can cancel this attack on any frame (windup, active, or recovery).
@export var dodge_cancel_any_frame: bool = false
@export var combo_input_start: int = 0
@export var combo_input_end: int = -1

@export_group("Animation")
@export var animation_fit: AnimationFit = AnimationFit.SPEED
@export var animation_speed: float = 1.0
@export var clip_contact_time: float = 0.0
@export var fade_in_frames: int = -1
@export var fade_out_frames: int = -1

@export_group("Slash")
@export var slash: SlashData
@export var slash_frame: int = -1

@export_group("VFX")
@export var vfx: AttackVfxData
@export var vfx_frame: int = -1

@export_group("Audio")
@export var windup_sfx: StringName = &""
@export var swing_sfx: StringName = &""
@export var hit_sfx: StringName = &""
@export var swing_sfx_frame: int = -1

@export_group("Hitbox")
## Local offset in attacker space (+Z forward, +Y up).
@export var hitbox_offset: Vector3 = Vector3(0.0, 1.05, 1.05)
@export var hitbox_size: Vector3 = Vector3(1.5, 1.2, 1.5)
## Local knockback velocity in attacker space (+Z away from attacker, +Y up).
@export var knockback: Vector3 = Vector3(0.0, 1.2, 4.0)

@export_group("Impact")
@export_range(0.0, 0.2, 0.005) var hit_stop: float = 0.04
@export_range(0.0, 1.0, 0.05) var screen_shake: float = 0.3
@export_range(0.5, 2.0, 0.05) var impact_size: float = 1.0

@export_group("Weight & Gravitas")
## Enables Sekiro/GoW-style non-linear attack pacing (slow coil + apex hang -> explosive snap -> heavy settle).
@export var use_weighty_pacing: bool = false
## Normalized fraction of startup where the overhead apex hang begins (0..1).
@export_range(0.1, 0.85, 0.01) var apex_start_ratio: float = 0.40
## Normalized fraction of startup where the violent downswing snap begins (0..1).
@export_range(0.2, 0.95, 0.01) var apex_end_ratio: float = 0.80
## Relative animation tempo during initial draw-back coil.
@export_range(0.1, 3.0, 0.05) var coil_speed_scale: float = 1.05
## Relative animation tempo during apex hang ("hold at top" tension).
@export_range(0.05, 2.0, 0.05) var apex_speed_scale: float = 0.25
## Relative animation tempo during the pre-contact downswing snap.
@export_range(0.5, 4.0, 0.05) var snap_speed_scale: float = 2.40
## Relative animation tempo through active frames.
@export_range(0.5, 3.0, 0.05) var active_speed_scale: float = 1.35
## Relative animation tempo during follow-through recovery settle.
@export_range(0.3, 2.0, 0.05) var recovery_speed_scale: float = 0.85
## Lunge multiplier during coil/apex (planted feet brace) vs explosive snap/active surge.
@export_range(0.0, 1.5, 0.05) var coil_lunge_scale: float = 0.15
@export_range(0.5, 3.5, 0.05) var snap_lunge_scale: float = 2.15
## Radians/sec facing tracking allowed during early windup before committing to the downswing.
@export_range(0.0, 12.0, 0.25) var windup_turn_rate: float = 5.5
## Camera distance offset during windup (negative pulls camera slightly closer for tension).
@export_range(-1.5, 1.5, 0.05) var windup_camera_zoom: float = 0.0
## Instant camera distance recoil kick on strike impact (positive kicks outward).
@export_range(0.0, 1.5, 0.05) var impact_camera_punch: float = 0.0

@export_group("Element & Status")
@export var element: StringName = &"physical"
@export var is_heavy_finisher: bool = false
@export var status_element: StringName = &""
@export var status_amount: float = 0.0


func get_committed_frames() -> int:
	return startup_frames + active_frames


func get_total_frames() -> int:
	return startup_frames + active_frames + recovery_frames


func get_chain_frame() -> int:
	return chain_frame if chain_frame >= 0 else get_committed_frames()


func get_cancel_frame() -> int:
	return cancel_frame if cancel_frame >= 0 else get_committed_frames()


func accepts_combo_input(frame: float) -> bool:
	if frame < combo_input_start:
		return false
	return combo_input_end < 0 or frame <= combo_input_end


func get_slash_frame() -> int:
	return slash_frame if slash_frame >= 0 else startup_frames


func get_vfx_frame() -> int:
	return vfx_frame if vfx_frame >= 0 else startup_frames


func get_swing_sfx_frame() -> int:
	return swing_sfx_frame if swing_sfx_frame >= 0 else get_slash_frame()


func is_active_at(frame: float) -> bool:
	return frame >= startup_frames and frame < get_committed_frames()


func get_animation_speed(clip_length: float) -> float:
	match animation_fit:
		AnimationFit.CONTACT:
			if clip_contact_time > 0.0 and startup_frames > 0:
				return clip_contact_time / frames_to_seconds(startup_frames)
		AnimationFit.WHOLE_ATTACK:
			if clip_length > 0.0 and get_total_frames() > 0:
				return clip_length / frames_to_seconds(get_total_frames())
	return animation_speed


## Returns the real-time animation speed multiplier for the given attack frame.
## Startup segments are normalized so the clip still reaches `clip_contact_time`
## right on `startup_frames` despite dramatic slow-hang -> fast-snap contrast.
func get_animation_pace_multiplier(frame: float) -> float:
	if not use_weighty_pacing or startup_frames <= 0:
		return 1.0
	var s_frames := float(startup_frames)
	if frame < s_frames:
		var u := clampf(frame / s_frames, 0.0, 1.0)
		var a0 := clampf(apex_start_ratio, 0.05, 0.9)
		var a1 := clampf(apex_end_ratio, a0 + 0.05, 0.98)
		var w_coil := a0
		var w_apex := a1 - a0
		var w_snap := 1.0 - a1
		var avg := maxf(w_coil * coil_speed_scale + w_apex * apex_speed_scale + w_snap * snap_speed_scale, 0.05)
		if u < a0:
			return coil_speed_scale / avg
		elif u < a1:
			return apex_speed_scale / avg
		return snap_speed_scale / avg
	if frame < float(get_committed_frames()):
		return active_speed_scale
	return recovery_speed_scale


## Returns forward lunge multiplier: feet brace during coil/apex, then surge on the downswing snap.
func get_lunge_multiplier(frame: float) -> float:
	if not use_weighty_pacing or startup_frames <= 0:
		return 1.0
	var snap_frame := float(startup_frames) * clampf(apex_end_ratio - 0.05, 0.1, 0.95)
	if frame < snap_frame:
		return coil_lunge_scale
	return snap_lunge_scale


## True during early windup when the player can subtly re-aim before the downswing commits.
func can_track_facing_at(frame: float) -> bool:
	if not use_weighty_pacing or windup_turn_rate <= 0.0 or startup_frames <= 0:
		return false
	return frame < float(startup_frames) * clampf(apex_end_ratio - 0.12, 0.1, 0.9)


func get_fade_in() -> float:
	return fade_to_seconds(fade_in_frames)


func get_fade_out() -> float:
	return fade_to_seconds(fade_out_frames)


static func frames_to_seconds(frames: float) -> float:
	return frames / FPS


static func fade_to_seconds(frames: int) -> float:
	return frames / FPS if frames >= 0 else -1.0
