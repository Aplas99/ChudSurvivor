class_name Zombie3D
extends CharacterBody3D

## Native 3D isometric zombie enemy using UAL2_Standard_RM.glb with full
## combat: scratch attack hitbox window, taking damage, knockback, hit flash,
## hit stop, parry stagger, and death.

signal died(enemy: Zombie3D)

@export_group("Movement & AI")
@export var walk_speed: float = 1.5
@export var chase_speed: float = 2.2
@export var aggro_range: float = 9.0
@export var patrol_radius: float = 2.4
@export var idle_pause: float = 1.4
@export var turn_speed: float = 8.0
@export var friction: float = 16.0
@export var gravity: float = 24.0

@export_group("Attack")
@export var attack_reach: float = 1.65
@export var attack_damage: float = 12.0
@export var attack_knockback: Vector3 = Vector3(0.0, 1.0, 4.5)
@export var attack_speed: float = 1.0
@export var attack_hit_start: float = 0.48
@export var attack_hit_end: float = 0.78
@export var attack_hitbox_offset: Vector3 = Vector3(0.0, 1.0, 0.95)
@export var attack_hitbox_size: Vector3 = Vector3(1.2, 1.3, 1.25)
@export var attack_hit_stop: float = 0.06
@export_range(0.0, 1.0) var attack_screen_shake: float = 0.35
@export var attack_cooldown: float = 1.0

@export_group("Hit Reaction")
@export var stagger_time: float = 0.35
@export var parry_stagger_time: float = 1.2
@export_range(0.0, 2.0) var knockback_scale: float = 1.0
@export var corpse_time: float = 0.6
@export var corpse_fade_time: float = 0.4
@export var xp_reward: float = 35.0
@export var drop_xp_pickups: bool = true
@export var xp_pickup_style: XpPickup3D.PickupStyle = XpPickup3D.PickupStyle.GOLD_GEM

@export_group("Visuals & Animations")
@export var tint_color: Color = Color(0.68, 0.88, 0.62, 1.0)
@export var animation_blend: float = 0.2
@export var root_bone: StringName = &"root"
@export var animations: Dictionary[StringName, StringName] = {
	&"idle": &"Zombie_Idle",
	&"walk": &"Zombie_Walk_Fwd",
	&"scratch": &"Zombie_Scratch",
	&"hit": &"Hit_Knockback",
}

@onready var model_pivot: Node3D = $ModelPivot
@onready var body_visual: Node3D = $ModelPivot/Body
@onready var hurtbox: HurtboxComponent = $Hurtbox
@onready var health: HealthComponent = $HealthComponent
@onready var hit_flash: HitFlashComponent = $HitFlash
@onready var attack_hitbox: HitboxComponent = $AttackHitbox

var animation_player: AnimationPlayer
var time: TimeScaleComponent
var status: StatusEffectComponent
var facing_dir: Vector3 = Vector3.BACK

var _spawn_pos: Vector3 = Vector3.ZERO
var _patrol_target: Vector3 = Vector3.ZERO
var _pause_timer: float = 0.0
var _attack_time: float = -1.0
var _attack_cooldown_timer: float = 0.0
var _stagger_timer: float = 0.0
var _clip_speed: float = 1.0
var _current_clip: StringName = &""


func _ready() -> void:
	add_to_group(&"enemies")
	time = TimeScaleComponent.ensure(self)
	time.scale_changed.connect(_on_time_scale_changed)
	status = StatusEffectComponent.ensure(self)
	var feedback := HitFeedbackService.get_service(self)
	if feedback and feedback.is_bullet_time_active():
		time.set_world_scale(feedback.get_enemy_time_scale())

	if hurtbox:
		hurtbox.hurt.connect(_on_hurt)
	if health:
		health.died.connect(_on_died)
	if attack_hitbox:
		attack_hitbox.source = self
		attack_hitbox.hit_blocked.connect(_on_attack_blocked)

	_spawn_pos = global_position
	_patrol_target = _spawn_pos
	_pause_timer = randf_range(0.3, idle_pause)
	_apply_tint()
	_setup_animation()
	_play_anim(&"idle")


func _physics_process(delta: float) -> void:
	var dt := delta * time.scale
	if not is_on_floor():
		velocity.y -= gravity * dt
	else:
		velocity.y = 0.0

	if (health and health.is_dead()) or _stagger_timer > 0.0 or (status and status.is_frozen()):
		_stagger_timer = maxf(_stagger_timer - dt, 0.0)
		velocity.x = move_toward(velocity.x, 0.0, friction * dt)
		velocity.z = move_toward(velocity.z, 0.0, friction * dt)
		time.move_body(self)
		return

	_update_behavior(dt)
	time.move_body(self)


func is_staggered() -> bool:
	return _stagger_timer > 0.0


func stagger(duration: float) -> void:
	_stagger_timer = maxf(_stagger_timer, duration)


func _update_behavior(delta: float) -> void:
	_attack_cooldown_timer = maxf(_attack_cooldown_timer - delta, 0.0)

	if _attack_time >= 0.0:
		_update_attack(delta)
		return

	var target := _find_player()
	if target != null:
		var to_player := target.global_position - global_position
		to_player.y = 0.0
		var dist := to_player.length()

		if dist <= attack_reach and _attack_cooldown_timer <= 0.0:
			_start_attack(to_player)
			return
		elif dist <= aggro_range and dist > attack_reach * 0.85:
			_move_in_direction(to_player.normalized(), chase_speed, delta)
			return

	_update_patrol(delta)


func _start_attack(to_target: Vector3) -> void:
	if to_target.length_squared() > 0.001:
		facing_dir = to_target.normalized()
		model_pivot.rotation.y = atan2(facing_dir.x, facing_dir.z)
	velocity.x = 0.0
	velocity.z = 0.0
	_attack_time = 0.0
	_play_anim(&"scratch", attack_speed, true)
	AudioManager.play_sfx_at(self, &"enemy_attack", global_position)


func _update_attack(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, friction * delta)
	velocity.z = move_toward(velocity.z, 0.0, friction * delta)
	_attack_time += delta * attack_speed

	if _attack_time >= attack_hit_start and _attack_time < attack_hit_end:
		if attack_hitbox and not attack_hitbox.is_active():
			attack_hitbox.activate(
				attack_damage,
				attack_knockback,
				attack_hitbox_offset,
				attack_hitbox_size,
				facing_dir
			)
			attack_hitbox.hit_stop = attack_hit_stop
			attack_hitbox.screen_shake = attack_screen_shake
	elif attack_hitbox:
		attack_hitbox.deactivate()

	if _attack_time >= _clip_length(&"scratch"):
		_end_attack()


func _end_attack() -> void:
	if attack_hitbox:
		attack_hitbox.deactivate()
	if _attack_time >= 0.0:
		_attack_cooldown_timer = attack_cooldown
	_attack_time = -1.0


func _update_patrol(delta: float) -> void:
	if patrol_radius <= 0.0:
		velocity.x = move_toward(velocity.x, 0.0, friction * delta)
		velocity.z = move_toward(velocity.z, 0.0, friction * delta)
		_play_anim(&"idle")
		return

	if _pause_timer > 0.0:
		_pause_timer -= delta
		velocity.x = move_toward(velocity.x, 0.0, friction * delta)
		velocity.z = move_toward(velocity.z, 0.0, friction * delta)
		_play_anim(&"idle")
		if _pause_timer <= 0.0:
			var angle := randf() * TAU
			var dist := randf_range(0.6, patrol_radius)
			_patrol_target = _spawn_pos + Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
		return

	var to_patrol := _patrol_target - global_position
	to_patrol.y = 0.0
	if to_patrol.length() < 0.35 or is_on_wall():
		_pause_timer = randf_range(idle_pause * 0.7, idle_pause * 1.3)
		velocity.x = 0.0
		velocity.z = 0.0
		_play_anim(&"idle")
		return

	_move_in_direction(to_patrol.normalized(), walk_speed, delta)


func _move_in_direction(dir: Vector3, speed: float, delta: float) -> void:
	var eff_speed := speed * (status.get_move_speed_multiplier() if status else 1.0)
	facing_dir = dir
	velocity.x = dir.x * eff_speed
	velocity.z = dir.z * eff_speed
	var target_yaw := atan2(dir.x, dir.z)
	model_pivot.rotation.y = lerp_angle(model_pivot.rotation.y, target_yaw, 1.0 - exp(-turn_speed * delta))
	_play_anim(&"walk", maxf(eff_speed / 1.4, 0.75))


func _on_hurt(from_hitbox: HitboxComponent) -> void:
	_end_attack()
	velocity = from_hitbox.knockback * knockback_scale
	stagger(stagger_time)
	_play_anim(&"hit", 1.0, true)


func _on_attack_blocked(_target: Node, perfect: bool) -> void:
	if perfect:
		_end_attack()
		stagger(parry_stagger_time)
		_play_anim(&"hit", 0.85, true)
		if hit_flash:
			hit_flash.flash(Color(1.0, 0.82, 0.35))


func _on_died() -> void:
	_end_attack()
	if hurtbox:
		hurtbox.invulnerable = true
	collision_layer = 0
	_play_anim(&"hit", 0.8, true)
	AudioManager.play_sfx_at(self, &"enemy_death", global_position)
	_grant_kill_rewards()
	died.emit(self)

	get_tree().create_timer(corpse_time).timeout.connect(func() -> void:
		if not is_inside_tree():
			return
		var tween := create_tween()
		tween.tween_property(model_pivot, ^"scale", Vector3(0.05, 0.05, 0.05), corpse_fade_time) \
			.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tween.finished.connect(queue_free))


func _on_time_scale_changed(_new_scale: float) -> void:
	_apply_animation_speed()


func _apply_animation_speed() -> void:
	if animation_player:
		animation_player.speed_scale = _clip_speed * time.scale


func _find_player() -> Node3D:
	var node := get_tree().get_first_node_in_group(&"player")
	return node as Node3D if node is Node3D else null


func _grant_kill_rewards() -> void:
	var player := _find_player() as Player3D
	if player != null and player.cards:
		player.cards.notify_enemy_killed(player, self)
	if xp_reward <= 0.0:
		return
	if drop_xp_pickups and is_inside_tree():
		var fx_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root
		XpPickup3D.spawn_drop_burst(fx_parent, global_position, xp_reward, global_position.y, xp_pickup_style)
	elif player != null and player.experience:
		player.experience.add_xp(xp_reward)


func _setup_animation() -> void:
	var players := body_visual.find_children("*", "AnimationPlayer", true, false)
	var skeletons := body_visual.find_children("*", "Skeleton3D", true, false)
	if players.is_empty():
		push_warning("Zombie3D: no AnimationPlayer found under ModelPivot/Body.")
		return

	animation_player = players[0] as AnimationPlayer
	for key: StringName in [&"idle", &"walk"]:
		var clip := _resolve_clip(key)
		if not clip.is_empty():
			animation_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR

	if not skeletons.is_empty():
		var root := animation_player.get_node(animation_player.root_node)
		animation_player.root_motion_track = NodePath("%s:%s" % [root.get_path_to(skeletons[0]), root_bone])


func _apply_tint() -> void:
	for node in body_visual.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var base_mat := mi.mesh.surface_get_material(s)
			var mat: StandardMaterial3D
			if base_mat is StandardMaterial3D:
				mat = base_mat.duplicate() as StandardMaterial3D
				mat.albedo_color *= tint_color
			else:
				mat = StandardMaterial3D.new()
				mat.albedo_color = tint_color
			mi.set_surface_override_material(s, mat)


func _clip_length(key: StringName) -> float:
	var clip := _resolve_clip(key)
	if not clip.is_empty() and animation_player:
		return animation_player.get_animation(clip).length
	return attack_hit_end


func _resolve_clip(key: StringName) -> StringName:
	if animation_player == null:
		return &""
	var mapped: StringName = animations.get(key, key)
	if animation_player.has_animation(mapped):
		return mapped
	for candidate in animation_player.get_animation_list():
		if String(candidate).ends_with(String(mapped)):
			return candidate
	return &""


func _play_anim(key: StringName, speed: float = 1.0, restart: bool = false) -> void:
	var clip := _resolve_clip(key)
	if clip.is_empty():
		return
	_clip_speed = speed
	_apply_animation_speed()
	if _current_clip == clip and not restart and animation_player.is_playing():
		return
	_current_clip = clip
	if restart:
		animation_player.stop(true)
	animation_player.play(clip, animation_blend)
