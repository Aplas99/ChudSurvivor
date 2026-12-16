class_name DefenseController
extends Node

## Owns the player's 3D defensive rules and timing windows:
##  - Block (hold Right-Click / K): stops hits from the front arc. A hit within
##    perfect_block_window of raising the guard is a PARRY: no pushback, the
##    attacker is staggered, gold flash + pulse, slow-mo, and an MP reward.
##  - Dash guard: Sword Dash stops frontal hits (normal block, no parry).
##  - Perfect dodge: an attack evaded during the first perfect_dodge_window of
##    a dodge triggers cyan flash + pulse, slow-mo, and an MP reward.

signal perfect_dodged(hitbox: HitboxComponent)
signal guarded(hitbox: HitboxComponent, perfect: bool)

@export var hurtbox: HurtboxComponent
@export var mana: ManaComponent
@export var hit_flash: HitFlashComponent

@export_category("Block & Parry")
@export var perfect_block_window: float = 0.18
@export var perfect_block_rearm: float = 0.35
@export var block_pushback: float = 4.2
@export_range(0.0, 1.0) var block_move_multiplier: float = 0.25
@export var parry_mana_reward: float = 12.0
@export var parry_slow_duration: float = 0.25
@export var parry_slow_scale: float = 0.4
## Minimum dot(facing, to_attacker) for frontal guard (-0.15 = generous ~195° front arc).
@export var guard_arc_dot: float = -0.15

@export_category("Perfect Dodge & Bullet Time")
@export var perfect_dodge_window: float = 0.18
@export var perfect_dodge_rearm: float = 0.25
@export var perfect_dodge_mana_reward: float = 8.0
@export var bullet_time_duration: float = 1.15
@export var bullet_time_enemy_scale: float = 0.25
@export var bullet_time_player_scale: float = 0.92

var block_active: bool = false
var dash_guard_active: bool = false

var _player: Node3D
var _block_time: float = 0.0
var _rearm_timer: float = 0.0
var _can_parry: bool = false
var _dodging: bool = false
var _dodge_time: float = 0.0
var _dodge_rearm_timer: float = 0.0
var _can_perfect_dodge: bool = true
var _perfect_this_dodge: bool = false


func _ready() -> void:
	_player = owner as Node3D
	if hurtbox:
		hurtbox.guard = guard
		hurtbox.evaded.connect(_on_evaded)
		hurtbox.blocked.connect(_on_blocked)


func update_timers(delta: float) -> void:
	if block_active:
		_block_time += delta
	else:
		_rearm_timer = maxf(_rearm_timer - delta, 0.0)
	if _dodging:
		_dodge_time += delta
	else:
		_dodge_rearm_timer = maxf(_dodge_rearm_timer - delta, 0.0)


func begin_block() -> void:
	block_active = true
	_block_time = 0.0
	_can_parry = _rearm_timer <= 0.0


func end_block() -> void:
	block_active = false
	_rearm_timer = perfect_block_rearm


func is_parry_window() -> bool:
	return block_active and _can_parry and _block_time <= perfect_block_window


func begin_dodge() -> void:
	_dodging = true
	_dodge_time = 0.0
	_can_perfect_dodge = _dodge_rearm_timer <= 0.0
	_perfect_this_dodge = false


func end_dodge() -> void:
	_dodging = false
	_dodge_rearm_timer = perfect_dodge_rearm


func get_effective_perfect_dodge_window() -> float:
	var bonus := 0.0
	if _player is Player3D and (_player as Player3D).cards:
		bonus = (_player as Player3D).cards.perfect_dodge_window_bonus
	return perfect_dodge_window + bonus


func get_effective_bullet_time_duration() -> float:
	var bonus := 0.0
	if _player is Player3D and (_player as Player3D).cards:
		bonus = (_player as Player3D).cards.bullet_time_duration_bonus
	return bullet_time_duration + bonus


func guard(hitbox: HitboxComponent) -> HurtboxComponent.Result:
	if not (block_active or dash_guard_active) or not _is_in_front(hitbox):
		return HurtboxComponent.Result.HIT
	if is_parry_window():
		return HurtboxComponent.Result.PARRIED
	return HurtboxComponent.Result.BLOCKED


func _is_in_front(hitbox: HitboxComponent) -> bool:
	if _player == null:
		return true
	var attacker: Node3D = hitbox.source as Node3D if hitbox.source is Node3D else hitbox
	var to_attacker := attacker.global_position - _player.global_position
	to_attacker.y = 0.0
	if to_attacker.length_squared() < 0.0001:
		return true
	var facing: Vector3 = _player.get(&"facing_dir") if _player.get(&"facing_dir") is Vector3 else Vector3.BACK
	return facing.normalized().dot(to_attacker.normalized()) >= guard_arc_dot


func _on_blocked(hitbox: HitboxComponent, perfect: bool) -> void:
	if perfect:
		_can_parry = false
		if mana:
			mana.restore(parry_mana_reward)
		var feedback := HitFeedbackService.get_service(self)
		if feedback:
			feedback.slow_motion(parry_slow_duration, parry_slow_scale)
		_pulse(PulseIndicator3D.PARRY_COLOR, "PARRY")
	elif block_active and _player is CharacterBody3D:
		var attacker: Node3D = hitbox.source as Node3D if hitbox.source is Node3D else hitbox
		var away := _player.global_position - attacker.global_position
		away.y = 0.0
		away = away.normalized() if away.length_squared() > 0.0001 else -Vector3.BACK
		var body := _player as CharacterBody3D
		body.velocity.x = away.x * block_pushback
		body.velocity.z = away.z * block_pushback
	guarded.emit(hitbox, perfect)


func _on_evaded(hitbox: HitboxComponent) -> void:
	var is_invuln: bool = bool(_player.get(&"is_invulnerable")) if _player else false
	var eff_window := get_effective_perfect_dodge_window()
	if not _dodging or not is_invuln or not _can_perfect_dodge or _perfect_this_dodge \
			or _dodge_time > eff_window:
		return
	_perfect_this_dodge = true
	if mana:
		mana.restore(perfect_dodge_mana_reward)
	var feedback := HitFeedbackService.get_service(self)
	if feedback:
		feedback.start_bullet_time(
			get_effective_bullet_time_duration(),
			bullet_time_enemy_scale,
			bullet_time_player_scale
		)
	_pulse(PulseIndicator3D.PERFECT_DODGE_COLOR, "BULLET TIME")
	AudioManager.play_sfx(self, &"perfect_dodge")
	perfect_dodged.emit(hitbox)


func _pulse(color: Color, text: String) -> void:
	if hit_flash:
		hit_flash.flash(Color(minf(color.r, 1.0), minf(color.g, 1.0), minf(color.b, 1.0)))
	var scene := get_tree().current_scene
	PulseIndicator3D.spawn(
		scene if scene else get_tree().root,
		_player.global_position + Vector3(0.0, 1.15, 0.0),
		color,
		text,
		1.35
	)
