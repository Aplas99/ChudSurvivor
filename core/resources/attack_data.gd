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


func get_fade_in() -> float:
	return fade_to_seconds(fade_in_frames)


func get_fade_out() -> float:
	return fade_to_seconds(fade_out_frames)


static func frames_to_seconds(frames: float) -> float:
	return frames / FPS


static func fade_to_seconds(frames: int) -> float:
	return frames / FPS if frames >= 0 else -1.0
