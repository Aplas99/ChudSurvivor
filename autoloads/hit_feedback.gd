class_name HitFeedbackService
extends Node

## Autoload (HitFeedback). Global combat "juice" for landed, blocked, and
## parried hits: per-actor hit stop, camera trauma shake, global slow motion,
## 3D impact sparks, and floating 3D damage numbers.

static var _instance: HitFeedbackService


static func get_service(from: Node) -> HitFeedbackService:
	if is_instance_valid(_instance):
		return _instance
	if from and from.is_inside_tree():
		var existing := from.get_tree().root.get_node_or_null(^"HitFeedback")
		if existing is HitFeedbackService:
			_instance = existing as HitFeedbackService
			return _instance
		var created := HitFeedbackService.new()
		created.name = &"HitFeedback"
		from.get_tree().root.add_child(created)
		_instance = created
		return _instance
	return null

var hit_stop_time_scale: float = 0.05

var block_color: Color = Color(1.6, 2.2, 3.2)
var parry_color: Color = Color(3.6, 2.6, 0.9)
var block_hit_stop: float = 0.03
var block_screen_shake: float = 0.15
var parry_hit_stop: float = 0.08
var parry_screen_shake: float = 0.45

var _slow_until_usec: int = 0
var _bullet_time_until_usec: int = 0
var _bullet_time_enemy_scale: float = 1.0
var _bullet_time_player_scale: float = 1.0
var _bullet_time_cooldown_until_usec: int = 0
var _bullet_time_overlay: BulletTimeOverlay


func _ready() -> void:
	_instance = self
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	if get_tree().paused:
		return
	var now := Time.get_ticks_usec()
	if _slow_until_usec > 0 and now >= _slow_until_usec:
		_slow_until_usec = 0
		Engine.time_scale = 1.0
	if _bullet_time_until_usec > 0:
		if now >= _bullet_time_until_usec:
			stop_bullet_time()
		else:
			_apply_bullet_time_to_actors()


func reset_time_scale() -> void:
	_slow_until_usec = 0
	Engine.time_scale = 1.0
	var was_bt := _bullet_time_until_usec > 0
	_bullet_time_until_usec = 0
	_bullet_time_enemy_scale = 1.0
	_bullet_time_player_scale = 1.0
	_apply_bullet_time_to_actors()
	if was_bt and is_instance_valid(_bullet_time_overlay):
		_bullet_time_overlay.trigger_exit()
	var audio := AudioManager.get_service(self)
	if audio:
		audio.set_bullet_time_active(false)
	_bullet_time_cooldown_until_usec = 0


func is_bullet_time_active() -> bool:
	return _bullet_time_until_usec > 0 and Time.get_ticks_usec() < _bullet_time_until_usec


func get_bullet_time_remaining() -> float:
	if not is_bullet_time_active():
		return 0.0
	return float(_bullet_time_until_usec - Time.get_ticks_usec()) / 1_000_000.0


func get_enemy_time_scale() -> float:
	return _bullet_time_enemy_scale if is_bullet_time_active() else 1.0


func get_player_time_scale() -> float:
	return _bullet_time_player_scale if is_bullet_time_active() else 1.0


## True Bullet Time (Bayonetta / Witch-Time style): slows enemies heavily while
## keeping the player fast and responsive. Includes a stacking guardrail so
## zero-cooldown dodging cannot permanently lock the world in slow motion.
func start_bullet_time(
		duration: float,
		enemy_scale: float = 0.25,
		player_scale: float = 0.92
) -> bool:
	if duration <= 0.0:
		return false
	var now := Time.get_ticks_usec()
	# Guardrail: do not infinitely stack while already in Bullet Time or during brief lockout.
	if is_bullet_time_active() or now < _bullet_time_cooldown_until_usec:
		return false
	var clamped_dur := clampf(duration, 0.15, 6.0)
	_bullet_time_enemy_scale = clampf(enemy_scale, 0.05, 1.0)
	_bullet_time_player_scale = clampf(player_scale, 0.2, 1.5)
	_bullet_time_until_usec = now + int(clamped_dur * 1_000_000.0)
	_apply_bullet_time_to_actors()
	_ensure_bullet_time_overlay()
	if is_instance_valid(_bullet_time_overlay):
		_bullet_time_overlay.trigger_enter()
	var audio := AudioManager.get_service(self)
	if audio:
		audio.set_bullet_time_active(true)
		audio.play(&"bullet_time_enter")
	return true


func stop_bullet_time() -> void:
	var was_active := _bullet_time_until_usec > 0
	if was_active:
		_bullet_time_cooldown_until_usec = Time.get_ticks_usec() + 250_000
	_bullet_time_until_usec = 0
	_bullet_time_enemy_scale = 1.0
	_bullet_time_player_scale = 1.0
	_apply_bullet_time_to_actors()
	if is_instance_valid(_bullet_time_overlay):
		_bullet_time_overlay.trigger_exit()
	var audio := AudioManager.get_service(self)
	if audio:
		audio.set_bullet_time_active(false)
		if was_active:
			audio.play(&"bullet_time_exit")


func _ensure_bullet_time_overlay() -> void:
	if is_instance_valid(_bullet_time_overlay) or not is_inside_tree():
		return
	_bullet_time_overlay = BulletTimeOverlay.new()
	_bullet_time_overlay.name = &"BulletTimeOverlay"
	add_child(_bullet_time_overlay)


func _apply_bullet_time_to_actors() -> void:
	if not is_inside_tree():
		return
	var enemy_s := _bullet_time_enemy_scale if _bullet_time_until_usec > 0 else 1.0
	var player_s := _bullet_time_player_scale if _bullet_time_until_usec > 0 else 1.0
	for enemy in get_tree().get_nodes_in_group(&"enemies"):
		var ts := TimeScaleComponent.find(enemy)
		if ts:
			ts.set_world_scale(enemy_s)
	for p in get_tree().get_nodes_in_group(&"player"):
		var ts := TimeScaleComponent.find(p)
		if ts:
			ts.set_world_scale(player_s)


func report_hit(hitbox: HitboxComponent, hurtbox: Area3D) -> void:
	hit_stop(hitbox, hurtbox, hitbox.hit_stop)
	_shake_camera(hitbox, hitbox.screen_shake)

	var point := _contact_point(hitbox, hurtbox)
	var dir := Vector3(hitbox.knockback.x, 0.0, hitbox.knockback.z)
	if dir.length_squared() < 0.001:
		dir = hurtbox.global_position - hitbox.global_position
		dir.y = 0.0
	if dir.length_squared() < 0.001:
		dir = Vector3.BACK

	var parent := _effect_parent(hitbox)
	var shown_damage := hitbox.damage
	if hurtbox.owner != null:
		var target_health := hurtbox.owner.get_node_or_null(^"HealthComponent") as HealthComponent
		if target_health != null and target_health.last_damage_taken > 0.0:
			shown_damage = target_health.last_damage_taken
	if not hitbox.suppress_default_hit_spark:
		HitSpark3D.spawn(parent, point, dir.normalized(), hitbox.impact_size, hitbox.hit_spark_tint)
	DamageNumber3D.spawn(parent, point, shown_damage, hitbox.impact_size)

	if hitbox.team == HitboxComponent.Team.PLAYER:
		var audio := AudioManager.get_service(self)
		if audio:
			var cue_id := hitbox.hit_sfx
			if cue_id.is_empty():
				cue_id = &"hit_heavy" if hitbox.impact_size >= 1.35 else &"hit_melee"
			audio.play_at(cue_id, point)
			if hitbox.hit_context != null and hitbox.hit_context.crit_tiers > 0:
				var crit_pitch := 1.0 + minf(float(hitbox.hit_context.crit_tiers - 1) * 0.08, 0.32)
				audio.play(&"hit_crit", {"pitch_scale": crit_pitch})


func report_block(hitbox: HitboxComponent, hurtbox: Area3D, perfect: bool) -> void:
	hit_stop(hitbox, hurtbox, parry_hit_stop if perfect else block_hit_stop)
	_shake_camera(hitbox, parry_screen_shake if perfect else block_screen_shake)

	var audio := AudioManager.get_service(self)
	if audio:
		audio.play(&"parry_perfect" if perfect else &"block_hit")

	var dir := hitbox.global_position - hurtbox.global_position
	dir.y = 0.0
	if dir.length_squared() < 0.001:
		dir = Vector3.BACK

	HitSpark3D.spawn(
		_effect_parent(hitbox),
		_contact_point(hitbox, hurtbox),
		dir.normalized(),
		1.35 if perfect else 0.85,
		parry_color if perfect else block_color
	)


func hit_stop(hitbox: HitboxComponent, hurtbox: Area3D, duration: float) -> void:
	if duration <= 0.0:
		return
	var target_time := TimeScaleComponent.find(hurtbox.owner)
	if target_time:
		target_time.hit_stop(duration, hit_stop_time_scale)
	var attacker_time := TimeScaleComponent.find(hitbox.source)
	if attacker_time and attacker_time != target_time and hitbox.claim_attacker_hit_stop():
		attacker_time.hit_stop(duration, hit_stop_time_scale)


func slow_motion(duration: float, time_scale: float) -> void:
	if duration <= 0.0:
		return
	var until := Time.get_ticks_usec() + int(duration * 1_000_000.0)
	if until > _slow_until_usec:
		_slow_until_usec = until
		Engine.time_scale = time_scale


func _shake_camera(from: Node, amount: float) -> void:
	if amount <= 0.0:
		return
	var cam := from.get_viewport().get_camera_3d()
	if cam == null:
		return
	var cur: Node = cam
	while cur != null:
		if cur.has_method(&"add_trauma"):
			cur.call(&"add_trauma", amount)
			return
		cur = cur.get_parent()


func _contact_point(a: Area3D, b: Area3D) -> Vector3:
	return (a.global_position + b.global_position) * 0.5


func _effect_parent(from: Node) -> Node:
	var scene := from.get_tree().current_scene
	return scene if scene else from.get_tree().root
