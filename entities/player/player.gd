class_name Player3D
extends CharacterBody3D

## Native 3D action-combat player with 3-hit sword combo, 3D slash trails,
## Sword Dash, Block & Parry, Perfect Dodge, hit stop, hit flash, knockback,
## health/mana, and Female/Male Ranger variants.

signal died

enum State { LOCOMOTION, ATTACK, SWORD_DASH, DODGE, BLOCK, HURT, DEATH }

@export_group("Movement")
@export var move_speed: float = 5.5
@export var acceleration: float = 36.0
@export var turn_speed: float = 14.0
@export var gravity: float = 24.0

@export_group("Dodge")
@export var dodge_speed: float = 11.0
@export var dodge_duration: float = 0.28
@export var dodge_invulnerability: float = 0.24
@export var dodge_cooldown: float = 0.0

@export_group("Combat")
@export var weapon: WeaponData = preload("res://data/items/sword.tres")
@export var sword_dash: AttackData = preload("res://data/items/sword_dash.tres")
@export var sword_dash_mana_cost: float = 10.0
@export var sword_dash_cooldown: float = 0.8
@export var attack_buffer_frames: int = 10

@export_group("Damage & Guard")
@export var block_hold_time: float = 0.3
@export var hurt_duration: float = 0.35
@export var hurt_knockback_speed: float = 4.8
@export var hurt_invulnerability: float = 1.0
@export var death_restart_delay: float = 2.2

@export_group("Animations")
@export var animation_blend: float = 0.1
@export var animations: Dictionary[StringName, StringName] = {
	&"idle": &"Locomotion/HumanF_Idle01",
	&"run": &"Locomotion/HumanF_Run01_Forward",
	&"dodge": &"UAL2/Sword_Dash",
	&"sword_dash": &"UAL2/Sword_Dash",
	&"block": &"UAL2/Sword_Block",
	&"hit": &"UAL2/Hit_Knockback",
	&"death": &"UAL2/LayToIdle",
}
@export var animation_speeds: Dictionary[StringName, float] = {
	&"dodge": 2.4,
	&"block": 1.5,
	&"death": -1.0,
}

@onready var model_pivot: Node3D = $ModelPivot
@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var hitbox: HitboxComponent = $Hitbox
@onready var hurtbox: HurtboxComponent = $Hurtbox
@onready var health: HealthComponent = $HealthComponent
@onready var mana: ManaComponent = $ManaComponent
@onready var hit_flash: HitFlashComponent = $HitFlash
@onready var defense: DefenseController = $DefenseController
@onready var experience: ExperienceComponent = get_node_or_null(^"ExperienceComponent") as ExperienceComponent
@onready var cards: CardLoadoutComponent = get_node_or_null(^"CardLoadout") as CardLoadoutComponent

var outfit: CharacterOutfit
var time: TimeScaleComponent
var passives: PassiveLoadoutComponent
var relics: RelicLoadoutComponent
var powerups: PowerupBuffComponent

## Unit XZ facing vector (read by DefenseController for frontal guard checks).
var facing_dir: Vector3 = Vector3.BACK
var is_invulnerable: bool = false:
	set(value):
		is_invulnerable = value
		_update_hurtbox()

var state: State = State.LOCOMOTION
var last_hit: HitboxComponent
## Set by CardTriggerDispatcher.on_perfect_dodge when the player owns the
## Perfect-Dodge Instant Finisher card; next attack skips straight to Combo 3.
var next_attack_is_finisher: bool = false

var _current_attack: AttackData
var _attack_frame: float = 0.0
var _attack_pace_mult: float = 1.0
var _impact_camera_punched: bool = false
var _hitbox_activated_this_attack: bool = false
var _slash_spawned: bool = false
var _swing_sfx_played: bool = false
var _vfx_triggered: bool = false
var _attack_vfx_handle: Node = null
var _combo_index: int = 0
var _combo_queued: bool = false
var _attack_buffer: float = 0.0
var _since_attack_ended: float = 0.0
var _sword_dash_cd: float = 0.0

var _dodge_elapsed: float = 0.0
var _dodge_cd: float = 0.0
var _footstep_timer: float = 0.0
var _block_holding_pose: bool = false
var _forced_block: bool = false
var _hurt_timer: float = 0.0
var _grace_timer: float = 0.0
var _exit_blend: float = -1.0
var _default_collision_mask: int = 5


func _ready() -> void:
	add_to_group(&"player")
	_default_collision_mask = collision_mask
	outfit = _find_outfit()
	time = TimeScaleComponent.ensure(self)
	time.scale_changed.connect(_on_time_scale_changed)
	passives = get_node_or_null(^"PassiveLoadout") as PassiveLoadoutComponent
	if passives == null:
		passives = PassiveLoadoutComponent.new()
		passives.name = &"PassiveLoadout"
		add_child(passives)
	relics = get_node_or_null(^"RelicLoadout") as RelicLoadoutComponent
	if relics == null:
		relics = RelicLoadoutComponent.new()
		relics.name = &"RelicLoadout"
		add_child(relics)
	powerups = get_node_or_null(^"PowerupBuffs") as PowerupBuffComponent
	if powerups == null:
		powerups = PowerupBuffComponent.new()
		powerups.name = &"PowerupBuffs"
		add_child(powerups)
	if cards:
		passives.sync_from_levels(cards.passive_levels)
	var feedback := HitFeedbackService.get_service(self)
	if feedback and feedback.is_bullet_time_active():
		time.set_world_scale(feedback.get_player_time_scale())
	health.damaged.connect(_on_damaged)
	health.died.connect(_on_died)
	if hitbox:
		hitbox.source = self
		hitbox.hit_landed.connect(_on_hitbox_landed)
	if defense:
		defense.guarded.connect(_on_guarded)
		defense.perfect_dodged.connect(_on_perfect_dodged)
	_configure_loops()
	_play_anim(&"idle")


func _unhandled_input(event: InputEvent) -> void:
	if state == State.DEATH:
		return
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			if key_ev.physical_keycode == KEY_H and outfit:
				outfit.toggle_hood()
			elif key_ev.physical_keycode == KEY_SPACE or key_ev.physical_keycode == KEY_J:
				_queue_attack_input()
			elif key_ev.physical_keycode == KEY_SHIFT:
				_try_start_dodge()
			elif key_ev.physical_keycode == KEY_F:
				_try_start_sword_dash()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_queue_attack_input()


func _physics_process(delta: float) -> void:
	var dt := delta * time.scale
	_update_timers(dt)
	if relics:
		relics.tick_movement(Vector2(velocity.x, velocity.z).length() * dt, dt)

	if not is_on_floor():
		velocity.y -= gravity * dt
	else:
		velocity.y = 0.0

	match state:
		State.LOCOMOTION:
			_tick_locomotion(dt)
		State.ATTACK:
			_tick_attack(dt)
		State.SWORD_DASH:
			_tick_sword_dash(dt)
		State.DODGE:
			_tick_dodge(dt)
		State.BLOCK:
			_tick_block(dt)
		State.HURT:
			_tick_hurt(dt)
		State.DEATH:
			velocity.x = move_toward(velocity.x, 0.0, acceleration * dt)
			velocity.z = move_toward(velocity.z, 0.0, acceleration * dt)

	time.move_body(self)


## Exposed for testing & input hooks: raises guard immediately.
func start_block(forced: bool = false) -> void:
	if state == State.DEATH or state == State.HURT:
		return
	if state == State.ATTACK and _current_attack and _attack_frame < _current_attack.get_cancel_frame():
		return
	_exit_current_state()
	state = State.BLOCK
	_block_holding_pose = false
	_forced_block = forced
	defense.begin_block()
	_play_anim(&"block", 0.0, true)
	AudioManager.play_sfx(self, &"block_raise")


func stop_block() -> void:
	if state != State.BLOCK:
		return
	_forced_block = false
	defense.end_block()
	state = State.LOCOMOTION


## Exposed for testing & input hooks: begins a dodge with i-frames.
func start_dodge() -> void:
	_try_start_dodge()


## Exposed for testing & input hooks: queues or starts a combo swing.
func trigger_attack() -> void:
	_queue_attack_input()


func spawn_slash(slash: SlashData) -> void:
	SlashEffect.spawn(model_pivot, slash, time)


func _update_timers(dt: float) -> void:
	defense.update_timers(dt)
	_dodge_cd = maxf(_dodge_cd - dt, 0.0)
	_sword_dash_cd = maxf(_sword_dash_cd - dt, 0.0)
	_attack_buffer = maxf(_attack_buffer - dt * AttackData.FPS, 0.0)

	if state != State.ATTACK and state != State.SWORD_DASH:
		_since_attack_ended += dt
		if weapon and _since_attack_ended > weapon.combo_reset_time:
			_combo_index = 0

	if _grace_timer > 0.0:
		_grace_timer = maxf(_grace_timer - dt, 0.0)
		if _grace_timer <= 0.0:
			_update_hurtbox()


func _tick_locomotion(dt: float) -> void:
	if _wants_block() and is_on_floor():
		start_block()
		return
	if _attack_buffer > 0.0 and _has_combo():
		_enter_attack()
		return

	var move_dir := _get_camera_relative_input()
	var eff_speed := _get_effective_move_speed()
	if move_dir.length_squared() > 0.001:
		facing_dir = move_dir
		velocity.x = move_toward(velocity.x, move_dir.x * eff_speed, acceleration * dt)
		velocity.z = move_toward(velocity.z, move_dir.z * eff_speed, acceleration * dt)
		var target_yaw := atan2(move_dir.x, move_dir.z)
		model_pivot.rotation.y = lerp_angle(model_pivot.rotation.y, target_yaw, 1.0 - exp(-turn_speed * dt))
		_play_anim(&"run")
		if is_on_floor():
			var step_interval := clampf(0.34 * (move_speed / maxf(eff_speed, 1.0)), 0.19, 0.40)
			_footstep_timer -= dt
			if _footstep_timer <= 0.0:
				_footstep_timer = step_interval
				AudioManager.play_sfx(self, &"footstep")
	else:
		_footstep_timer = 0.08
		velocity.x = move_toward(velocity.x, 0.0, acceleration * dt)
		velocity.z = move_toward(velocity.z, 0.0, acceleration * dt)
		_play_anim(&"idle")


func _enter_attack() -> void:
	_exit_current_state()
	state = State.ATTACK
	_attack_buffer = 0.0
	_combo_queued = false
	_attack_frame = 0.0
	_hitbox_activated_this_attack = false
	_slash_spawned = false
	_swing_sfx_played = false
	_vfx_triggered = false

	var move_dir := _get_camera_relative_input()
	if move_dir.length_squared() > 0.001:
		facing_dir = move_dir
		model_pivot.rotation.y = atan2(facing_dir.x, facing_dir.z)

	var attack_idx := _combo_index
	var finisher_idx := weapon.combo_attacks.size() - 1
	if next_attack_is_finisher and finisher_idx >= 0:
		next_attack_is_finisher = false
		attack_idx = finisher_idx

	var base_atk := weapon.combo_attacks[attack_idx]
	var active_finisher := cards.get_effective_combo_finisher_id() if cards != null else &""
	if attack_idx == finisher_idx and not active_finisher.is_empty():
		_current_attack = ComboFinisherRegistry.build_override_attack(base_atk, active_finisher)
	elif cards != null and not cards.weapon_infusion.is_empty():
		_current_attack = ComboFinisherRegistry.build_infused_attack(base_atk, cards.weapon_infusion)
	else:
		_current_attack = base_atk
	_combo_index = (attack_idx + 1) % weapon.combo_attacks.size()
	_impact_camera_punched = false
	_attack_pace_mult = _current_attack.get_animation_pace_multiplier(0.0)
	_play_attack_anim(_current_attack)
	_sync_animation_speed_scale()
	if not is_zero_approx(_current_attack.windup_camera_zoom):
		_set_camera_action_zoom(_current_attack.windup_camera_zoom)
	if _current_attack.vfx:
		_attack_vfx_handle = _current_attack.vfx.on_attack_start(
			self, _current_attack, time, _get_attack_speed_multiplier()
		)
	if not _current_attack.windup_sfx.is_empty():
		AudioManager.play_sfx(self, _current_attack.windup_sfx)


func _tick_attack(dt: float) -> void:
	var prev_frame := _attack_frame
	_attack_frame += dt * AttackData.FPS * _get_attack_speed_multiplier()
	var atk := _current_attack

	_attack_pace_mult = atk.get_animation_pace_multiplier(_attack_frame)
	_sync_animation_speed_scale()

	if atk.can_track_facing_at(_attack_frame):
		var steer_dir := _get_camera_relative_input()
		if steer_dir.length_squared() > 0.001:
			var cur_yaw := atan2(facing_dir.x, facing_dir.z)
			var dst_yaw := atan2(steer_dir.x, steer_dir.z)
			var next_yaw := lerp_angle(cur_yaw, dst_yaw, 1.0 - exp(-atk.windup_turn_rate * dt))
			facing_dir = Vector3(sin(next_yaw), 0.0, cos(next_yaw)).normalized()
			model_pivot.rotation.y = next_yaw

	if atk.slash and not _slash_spawned and _attack_frame >= atk.get_slash_frame():
		_slash_spawned = true
		spawn_slash(atk.slash)

	if not _swing_sfx_played and _attack_frame >= atk.get_swing_sfx_frame():
		_swing_sfx_played = true
		var swing_cue := atk.swing_sfx if not atk.swing_sfx.is_empty() else &"sword_swing_light"
		AudioManager.play_sfx(self, swing_cue)

	if atk.vfx and not _vfx_triggered and _attack_frame >= atk.get_vfx_frame():
		_vfx_triggered = true
		atk.vfx.on_attack_trigger(self, atk, time, _attack_vfx_handle)
		_attack_vfx_handle = null

	if not _impact_camera_punched and _attack_frame >= float(atk.startup_frames):
		_impact_camera_punched = true
		_set_camera_action_zoom(0.0)
		if atk.impact_camera_punch > 0.0:
			_punch_camera_zoom(atk.impact_camera_punch)

	var skipped_active := not _hitbox_activated_this_attack \
		and prev_frame < float(atk.get_committed_frames()) \
		and _attack_frame >= float(atk.startup_frames)
	if atk.is_active_at(_attack_frame) or skipped_active:
		_enable_attack_hitbox(atk)
		_hitbox_activated_this_attack = true
	else:
		hitbox.deactivate()

	if _attack_frame >= atk.get_cancel_frame():
		if _wants_block() and is_on_floor():
			start_block()
			return

	if _attack_frame >= atk.get_chain_frame():
		if _combo_queued and _has_combo():
			_enter_attack()
			return
		if _get_camera_relative_input().length_squared() > 0.001:
			_finish_attack()
			return

	if _attack_frame >= atk.get_total_frames():
		_finish_attack()
		return

	if _attack_frame < atk.get_committed_frames():
		var lunge := atk.movement_force * atk.get_lunge_multiplier(_attack_frame)
		velocity.x = facing_dir.x * lunge
		velocity.z = facing_dir.z * lunge
	else:
		velocity.x = move_toward(velocity.x, 0.0, acceleration * dt)
		velocity.z = move_toward(velocity.z, 0.0, acceleration * dt)


func _finish_attack() -> void:
	hitbox.deactivate()
	_cancel_pending_attack_vfx()
	_attack_pace_mult = 1.0
	_sync_animation_speed_scale()
	_set_camera_action_zoom(0.0)
	if _current_attack:
		_exit_blend = _current_attack.get_fade_out()
	_current_attack = null
	_combo_queued = false
	_since_attack_ended = 0.0
	state = State.LOCOMOTION


func _try_start_sword_dash() -> void:
	if sword_dash == null or _sword_dash_cd > 0.0:
		return
	if state == State.HURT or state == State.DEATH or state == State.SWORD_DASH:
		return
	if state == State.ATTACK and _current_attack and _attack_frame < _current_attack.get_cancel_frame():
		return
	var free_mana := (cards != null and cards.free_sword_dash) or (powerups != null and powerups.is_mana_free())
	var mana_cost := 0.0 if free_mana else sword_dash_mana_cost
	if mana and not mana.spend(mana_cost):
		return

	_exit_current_state()
	state = State.SWORD_DASH
	if cards != null and not cards.weapon_infusion.is_empty():
		_current_attack = ComboFinisherRegistry.build_infused_attack(sword_dash, cards.weapon_infusion)
	else:
		_current_attack = sword_dash
	_attack_frame = 0.0
	_hitbox_activated_this_attack = false
	_slash_spawned = false
	_swing_sfx_played = false
	_vfx_triggered = false
	_combo_queued = false
	_combo_index = 0
	_attack_buffer = 0.0

	var move_dir := _get_camera_relative_input()
	if move_dir.length_squared() > 0.001:
		facing_dir = move_dir
		model_pivot.rotation.y = atan2(facing_dir.x, facing_dir.z)

	_set_pass_through_enemies(true)
	defense.dash_guard_active = true
	_play_attack_anim(sword_dash)
	_swing_sfx_played = true
	AudioManager.play_sfx(self, sword_dash.swing_sfx if not sword_dash.swing_sfx.is_empty() else &"sword_dash")
	if sword_dash.vfx:
		_attack_vfx_handle = sword_dash.vfx.on_attack_start(
			self, sword_dash, time, _get_attack_speed_multiplier()
		)


func _tick_sword_dash(dt: float) -> void:
	var prev_frame := _attack_frame
	_attack_frame += dt * AttackData.FPS * _get_attack_speed_multiplier()
	var atk := _current_attack
	var committed := atk.get_committed_frames()

	if atk.slash and not _slash_spawned and _attack_frame >= atk.get_slash_frame():
		_slash_spawned = true
		spawn_slash(atk.slash)

	if not _swing_sfx_played and _attack_frame >= atk.get_swing_sfx_frame():
		_swing_sfx_played = true
		var swing_cue := atk.swing_sfx if not atk.swing_sfx.is_empty() else &"sword_swing_light"
		AudioManager.play_sfx(self, swing_cue)

	if atk.vfx and not _vfx_triggered and _attack_frame >= atk.get_vfx_frame():
		_vfx_triggered = true
		atk.vfx.on_attack_trigger(self, atk, time, _attack_vfx_handle)
		_attack_vfx_handle = null

	var skipped_active := not _hitbox_activated_this_attack \
		and prev_frame < float(committed) \
		and _attack_frame >= float(atk.startup_frames)
	if atk.is_active_at(_attack_frame) or skipped_active:
		_enable_attack_hitbox(atk)
		_hitbox_activated_this_attack = true
	else:
		hitbox.deactivate()
		defense.dash_guard_active = false

	if _attack_frame >= atk.get_chain_frame():
		if _combo_queued and _has_combo():
			_sword_dash_cd = _get_effective_sword_dash_cooldown()
			_enter_attack()
			return
		if _get_camera_relative_input().length_squared() > 0.001:
			_end_sword_dash()
			return

	if _attack_frame >= atk.get_total_frames():
		_end_sword_dash()
		return

	if _attack_frame < committed:
		velocity.x = facing_dir.x * atk.movement_force
		velocity.z = facing_dir.z * atk.movement_force
	else:
		velocity.x = move_toward(velocity.x, 0.0, acceleration * dt)
		velocity.z = move_toward(velocity.z, 0.0, acceleration * dt)


func _end_sword_dash() -> void:
	hitbox.deactivate()
	_cancel_pending_attack_vfx()
	defense.dash_guard_active = false
	_set_pass_through_enemies(false)
	_sword_dash_cd = _get_effective_sword_dash_cooldown()
	if _current_attack:
		_exit_blend = _current_attack.get_fade_out()
	_current_attack = null
	_since_attack_ended = 0.0
	state = State.LOCOMOTION


func _try_start_dodge() -> void:
	if _dodge_cd > 0.0 or state == State.DODGE or state == State.HURT or state == State.DEATH:
		return
	var can_cancel_any := (cards != null and cards.dodge_cancels_any_frame) \
		or (_current_attack != null and _current_attack.dodge_cancel_any_frame)
	if not can_cancel_any and state == State.ATTACK and _current_attack and _attack_frame < _current_attack.get_cancel_frame():
		return

	_exit_current_state()
	state = State.DODGE
	_dodge_elapsed = 0.0

	var move_dir := _get_camera_relative_input()
	if move_dir.length_squared() > 0.001:
		facing_dir = move_dir
		model_pivot.rotation.y = atan2(facing_dir.x, facing_dir.z)

	_set_pass_through_enemies(true)
	is_invulnerable = true
	defense.begin_dodge()
	_play_anim(&"dodge", 0.0, true)
	AudioManager.play_sfx(self, &"dodge_whoosh")
	var fx_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root
	if fx_parent:
		DodgeVfx3D.spawn(fx_parent, self, dodge_duration)


func _tick_dodge(dt: float) -> void:
	_dodge_elapsed += dt
	var eff_iframes := dodge_duration if (cards and cards.full_dodge_iframes) else dodge_invulnerability
	is_invulnerable = _dodge_elapsed < eff_iframes

	if _dodge_elapsed >= dodge_duration:
		is_invulnerable = false
		defense.end_dodge()
		_set_pass_through_enemies(false)
		_dodge_cd = _get_effective_dodge_cooldown()
		state = State.LOCOMOTION
		return

	velocity.x = facing_dir.x * dodge_speed
	velocity.z = facing_dir.z * dodge_speed


func _tick_block(dt: float) -> void:
	if not _block_holding_pose and animation_player.current_animation_position >= block_hold_time:
		animation_player.pause()
		_block_holding_pose = true

	if not _forced_block and not _wants_block():
		stop_block()
		return

	var move_dir := _get_camera_relative_input()
	var eff_speed := _get_effective_move_speed()
	var target_vx := move_dir.x * eff_speed * defense.block_move_multiplier
	var target_vz := move_dir.z * eff_speed * defense.block_move_multiplier
	velocity.x = move_toward(velocity.x, target_vx, acceleration * 0.65 * dt)
	velocity.z = move_toward(velocity.z, target_vz, acceleration * 0.65 * dt)


func _tick_hurt(dt: float) -> void:
	_hurt_timer -= dt
	velocity.x = move_toward(velocity.x, 0.0, acceleration * 0.6 * dt)
	velocity.z = move_toward(velocity.z, 0.0, acceleration * 0.6 * dt)
	if _hurt_timer <= 0.0:
		state = State.LOCOMOTION


func _exit_current_state() -> void:
	hitbox.deactivate()
	_cancel_pending_attack_vfx()
	_attack_pace_mult = 1.0
	_sync_animation_speed_scale()
	_set_camera_action_zoom(0.0)
	if state == State.ATTACK:
		_current_attack = null
		_combo_queued = false
		_since_attack_ended = 0.0
	elif state == State.BLOCK:
		defense.end_block()
	elif state == State.DODGE:
		is_invulnerable = false
		defense.end_dodge()
		_set_pass_through_enemies(false)
	elif state == State.SWORD_DASH:
		defense.dash_guard_active = false
		_set_pass_through_enemies(false)
		_sword_dash_cd = _get_effective_sword_dash_cooldown()


func _queue_attack_input() -> void:
	if state == State.ATTACK or state == State.SWORD_DASH:
		if _current_attack and _current_attack.accepts_combo_input(_attack_frame):
			_combo_queued = true
	else:
		_attack_buffer = float(attack_buffer_frames)


func _enable_attack_hitbox(atk: AttackData) -> void:
	if hitbox == null or hitbox.is_active():
		return
	var base_dmg := weapon.base_damage if weapon else 18.0
	var final_dmg := base_dmg * atk.damage_multiplier
	var is_crit := false
	var crit_tiers := 0
	var kb := atk.knockback
	if cards:
		var rolled := cards.roll_melee_hit(base_dmg, atk.damage_multiplier)
		final_dmg = float(rolled.get("damage", final_dmg))
		is_crit = bool(rolled.get("is_crit", false))
		crit_tiers = int(rolled.get("crit_tiers", 0))
		kb = Vector3(kb.x, kb.y, kb.z * cards.knockback_multiplier)
	hitbox.activate(final_dmg, kb, atk.hitbox_offset, atk.hitbox_size, facing_dir)
	hitbox.hit_stop = atk.hit_stop
	hitbox.screen_shake = atk.screen_shake
	hitbox.impact_size = maxf(atk.impact_size, DamageNumber3D.HEAVY_SIZE) if is_crit else atk.impact_size
	hitbox.hit_sfx = atk.hit_sfx
	if atk.vfx:
		hitbox.hit_spark_tint = atk.vfx.hit_spark_tint
		hitbox.suppress_default_hit_spark = atk.vfx.suppress_default_hit_spark
	elif cards != null and not cards.weapon_infusion.is_empty():
		hitbox.hit_spark_tint = ComboFinisherRegistry.get_element_spark_tint(cards.weapon_infusion)
		hitbox.suppress_default_hit_spark = false
	else:
		hitbox.hit_spark_tint = Color(0.0, 0.0, 0.0, 0.0)
		hitbox.suppress_default_hit_spark = false

	var elem := atk.element
	if cards and not cards.weapon_infusion.is_empty():
		elem = cards.weapon_infusion
	var ability_id := &"sword_dash" if state == State.SWORD_DASH else &"sword_combo"
	var ctx := HitContext.create(self, ability_id, &"melee", elem, 0)
	ctx.is_heavy_finisher = atk.is_heavy_finisher
	ctx.crit_tiers = crit_tiers
	ctx.status_element = atk.status_element if not atk.status_element.is_empty() else (elem if elem != &"physical" else &"")
	ctx.status_amount = atk.status_amount if atk.status_amount > 0.0 else (30.0 if not ctx.status_element.is_empty() else 0.0)
	hitbox.hit_context = ctx


func _on_hitbox_landed(target: Node) -> void:
	if relics and hitbox and target is Node3D:
		var relic_mult := relics.consume_hit_damage_multiplier(target)
		if relic_mult > 1.001:
			var bonus_dmg := hitbox.damage * (relic_mult - 1.0)
			var thc := target.get_node_or_null(^"HealthComponent") as HealthComponent
			if thc and not thc.is_dead():
				thc.take_damage(bonus_dmg, null)
				var fx_p := get_tree().current_scene if get_tree().current_scene else get_tree().root
				DamageNumber3D.spawn(fx_p, (target as Node3D).global_position + Vector3(0.0, 1.45, 0.0), thc.last_damage_taken, 1.35)
	if cards and hitbox:
		cards.notify_attack_hit(self, target, hitbox.damage)
	if hitbox and hitbox.hit_context:
		ReactionResolver.resolve_hit(self, target, hitbox.damage, hitbox.hit_context)
		if cards:
			var sword_inf := cards.get_ability_infusions(&"sword")
			if sword_inf.size() >= 2:
				InfusionRegistry.apply_infusion_on_hit(self, target, hitbox.damage, sword_inf, hitbox.hit_context)
	if _current_attack and _current_attack.vfx and hitbox:
		var contact := hitbox.global_position
		if target is Node3D:
			var hurt := target.get_node_or_null(^"Hurtbox") as Node3D
			var target_pos := hurt.global_position if hurt else (target as Node3D).global_position + Vector3(0.0, 1.0, 0.0)
			contact = (hitbox.global_position + target_pos) * 0.5
		_current_attack.vfx.on_attack_hit(self, target, contact, _current_attack, time)


func _cancel_pending_attack_vfx() -> void:
	if _current_attack and _current_attack.vfx and is_instance_valid(_attack_vfx_handle):
		_current_attack.vfx.on_attack_cancel(self, _attack_vfx_handle)
		var audio := AudioManager.get_service(self)
		if audio:
			audio.stop_cue(&"electric_charge")
	elif is_instance_valid(_attack_vfx_handle):
		_attack_vfx_handle.queue_free()
	_attack_vfx_handle = null


func _on_guarded(from_hitbox: HitboxComponent, perfect: bool) -> void:
	if perfect and cards:
		cards.notify_parry(self, from_hitbox)


func _on_perfect_dodged(from_hitbox: HitboxComponent) -> void:
	if cards:
		cards.notify_perfect_dodge(self, from_hitbox)


func _on_damaged(amount: float, from_hitbox: HitboxComponent) -> void:
	last_hit = from_hitbox
	if cards:
		cards.notify_player_hurt(self, amount, from_hitbox)
	if health.is_dead():
		return
	_exit_current_state()
	state = State.HURT
	_hurt_timer = hurt_duration
	_grace_timer = hurt_invulnerability
	_update_hurtbox()

	var away := -facing_dir
	if is_instance_valid(from_hitbox):
		var attacker: Node3D = from_hitbox.source as Node3D if from_hitbox.source is Node3D else from_hitbox
		var diff := global_position - attacker.global_position
		diff.y = 0.0
		if diff.length_squared() > 0.001:
			away = diff.normalized()
	facing_dir = -away
	model_pivot.rotation.y = atan2(facing_dir.x, facing_dir.z)
	velocity.x = away.x * hurt_knockback_speed
	velocity.z = away.z * hurt_knockback_speed
	_play_anim(&"hit", 1.0, true)
	AudioManager.play_sfx(self, &"player_hurt")


func _on_died() -> void:
	_exit_current_state()
	next_attack_is_finisher = false
	state = State.DEATH
	_update_hurtbox()
	_play_anim(&"death", 0.0, true)
	AudioManager.play_sfx(self, &"player_death")
	died.emit()
	if death_restart_delay > 0.0:
		get_tree().create_timer(death_restart_delay).timeout.connect(func() -> void:
			if is_inside_tree():
				get_tree().reload_current_scene())


func _on_time_scale_changed(_new_scale: float) -> void:
	_sync_animation_speed_scale()


func _sync_animation_speed_scale() -> void:
	if animation_player and time:
		animation_player.speed_scale = time.scale * _attack_pace_mult


func _find_camera_rig() -> Node:
	if not is_inside_tree():
		return null
	var cam := get_viewport().get_camera_3d()
	var cur: Node = cam
	while cur != null:
		if cur.has_method(&"set_action_zoom_offset"):
			return cur
		cur = cur.get_parent()
	return null


func _set_camera_action_zoom(offset: float) -> void:
	var rig := _find_camera_rig()
	if rig:
		rig.call(&"set_action_zoom_offset", offset)


func _punch_camera_zoom(impulse: float) -> void:
	var rig := _find_camera_rig()
	if rig and rig.has_method(&"punch_zoom"):
		rig.call(&"punch_zoom", impulse)


func _update_hurtbox() -> void:
	if hurtbox:
		hurtbox.invulnerable = is_invulnerable or _grace_timer > 0.0 \
			or (health != null and health.is_dead())


func _set_pass_through_enemies(enabled: bool) -> void:
	if enabled:
		collision_mask = _default_collision_mask & ~4
	else:
		collision_mask = _default_collision_mask


func _wants_block() -> bool:
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) \
		or Input.is_physical_key_pressed(KEY_K) \
		or (InputMap.has_action(&"block") and Input.is_action_pressed(&"block"))


func _has_combo() -> bool:
	return weapon != null and not weapon.combo_attacks.is_empty()


func _get_camera_relative_input() -> Vector3:
	var raw := Vector2.ZERO
	if Input.is_action_pressed(&"ui_right") or Input.is_physical_key_pressed(KEY_D):
		raw.x += 1.0
	if Input.is_action_pressed(&"ui_left") or Input.is_physical_key_pressed(KEY_A):
		raw.x -= 1.0
	if Input.is_action_pressed(&"ui_up") or Input.is_physical_key_pressed(KEY_W):
		raw.y += 1.0
	if Input.is_action_pressed(&"ui_down") or Input.is_physical_key_pressed(KEY_S):
		raw.y -= 1.0

	if raw.length_squared() == 0.0:
		return Vector3.ZERO
	raw = raw.normalized()

	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector3(raw.x, 0.0, -raw.y).normalized()

	var right := cam.global_basis.x
	right.y = 0.0
	right = right.normalized()

	var forward := -cam.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()

	return (right * raw.x + forward * raw.y).normalized()


func _find_outfit() -> CharacterOutfit:
	for child in model_pivot.get_children():
		if child is CharacterOutfit:
			return child as CharacterOutfit
	return null


func _configure_loops() -> void:
	if animation_player == null:
		return
	for key: StringName in [&"idle", &"run"]:
		var clip: StringName = animations.get(key, &"")
		if not clip.is_empty() and animation_player.has_animation(clip):
			animation_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR


func _play_attack_anim(atk: AttackData) -> void:
	var clip := _resolve_clip(atk.animation)
	var clip_len := animation_player.get_animation(clip).length if not clip.is_empty() else 0.0
	var speed := atk.get_animation_speed(clip_len) * _get_attack_speed_multiplier()
	_play_anim(atk.animation, speed, true, atk.get_fade_in())
	if not atk.recovery_animation.is_empty():
		var rec := _resolve_clip(atk.recovery_animation)
		if not rec.is_empty():
			animation_player.queue(rec)


func _get_effective_move_speed() -> float:
	var base := cards.get_effective_move_speed() if cards else move_speed
	return base * (powerups.get_move_speed_multiplier() if powerups else 1.0)


func _get_attack_speed_multiplier() -> float:
	var base := cards.attack_speed_multiplier if cards else 1.0
	return base * (powerups.get_attack_speed_multiplier() if powerups else 1.0)


func _get_effective_dodge_cooldown() -> float:
	return 0.0 if (cards and cards.zero_dodge_cooldown) else dodge_cooldown


func _get_effective_sword_dash_cooldown() -> float:
	return 0.0 if (cards and cards.zero_sword_dash_cooldown) else sword_dash_cooldown


func _play_anim(key: StringName, speed: float = 0.0, restart: bool = false, blend: float = -1.0) -> void:
	if animation_player == null:
		return
	var clip := _resolve_clip(key)
	if clip.is_empty():
		return
	if blend < 0.0:
		blend = _exit_blend if _exit_blend >= 0.0 else animation_blend
	_exit_blend = -1.0

	if speed == 0.0:
		speed = animation_speeds.get(key, 1.0)

	if animation_player.current_animation == clip and not restart:
		if animation_player.get_animation(clip).loop_mode != Animation.LOOP_NONE and animation_player.is_playing():
			return
	animation_player.clear_queue()
	if restart:
		animation_player.stop(true)
	animation_player.play(clip, blend, speed, speed < 0.0)


func _resolve_clip(key: StringName) -> StringName:
	for candidate: StringName in [animations.get(key, &""), key, animations.get(&"idle", &"")]:
		if not candidate.is_empty() and animation_player.has_animation(candidate):
			return candidate
	return &""
