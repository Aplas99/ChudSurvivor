class_name HitboxComponent
extends Area3D

## Native 3D hitbox. Deals one attack's damage to overlapping HurtboxComponents
## while active. Each target is hit at most once per activation.

signal hit_landed(target: Node)
signal hit_blocked(target: Node, perfect: bool)

enum Team { PLAYER, ENEMY, NEUTRAL }

@export var team: Team = Team.PLAYER
@export var hit_limit: int = 0

var damage: float = 0.0
## World-space 3D knockback impulse (m/s).
var knockback: Vector3 = Vector3.ZERO
var source: Node

## Impact feedback forwarded to HitFeedback.
var hit_stop: float = 0.0
var screen_shake: float = 0.0
var impact_size: float = 1.0
var hit_spark_tint: Color = Color(0.0, 0.0, 0.0, 0.0)
var suppress_default_hit_spark: bool = false
var hit_sfx: StringName = &""
var hit_context: HitContext = null

var hit_targets: Dictionary[Node, bool] = {}

var _active: bool = false
var _attacker_hit_stop_used: bool = false

@onready var _shape_node: CollisionShape3D = $CollisionShape3D


func _ready() -> void:
	monitorable = false
	monitoring = false
	if source == null:
		source = owner
	if _shape_node.shape:
		_shape_node.shape = _shape_node.shape.duplicate()
	else:
		_shape_node.shape = BoxShape3D.new()


func _physics_process(_delta: float) -> void:
	if not _active:
		return
	for area in get_overlapping_areas():
		_try_hit(area)


## Activates the hitbox oriented along `forward` (unit XZ direction) relative to
## the attacker. `local_offset` is in attacker space (+Z = forward, +Y = up).
func activate(
		new_damage: float,
		local_knockback: Vector3,
		local_offset: Vector3,
		box_size: Vector3,
		forward: Vector3
) -> void:
	var dir := Vector3(forward.x, 0.0, forward.z)
	if dir.length_squared() < 0.0001:
		dir = Vector3.BACK
	else:
		dir = dir.normalized()

	var yaw := atan2(dir.x, dir.z)
	var rot := Basis(Vector3.UP, yaw)
	position = rot * local_offset
	basis = rot
	if _shape_node.shape is BoxShape3D:
		(_shape_node.shape as BoxShape3D).size = box_size
	activate_in_place(new_damage, rot * local_knockback)


func activate_in_place(new_damage: float, world_knockback: Vector3) -> void:
	damage = new_damage
	knockback = world_knockback
	hit_spark_tint = Color(0.0, 0.0, 0.0, 0.0)
	suppress_default_hit_spark = false
	hit_sfx = &""
	reset_hits()
	_active = true
	monitoring = true


func deactivate() -> void:
	_active = false
	monitoring = false


func is_active() -> bool:
	return _active


func reset_hits() -> void:
	hit_targets.clear()
	_attacker_hit_stop_used = false


func claim_attacker_hit_stop() -> bool:
	if _attacker_hit_stop_used:
		return false
	_attacker_hit_stop_used = true
	return true


func _try_hit(area: Area3D) -> void:
	if hit_limit > 0 and hit_targets.size() >= hit_limit:
		return
	var target: Node = area.owner if area.owner else area
	if target == source or hit_targets.has(target):
		return
	var hurtbox := area as HurtboxComponent
	if hurtbox == null:
		return
	var feedback := HitFeedbackService.get_service(self)
	match hurtbox.receive_hit(self):
		HurtboxComponent.Result.HIT:
			hit_targets[target] = true
			if feedback:
				feedback.report_hit(self, hurtbox)
			hit_landed.emit(target)
		HurtboxComponent.Result.BLOCKED:
			hit_targets[target] = true
			if feedback:
				feedback.report_block(self, hurtbox, false)
			hit_blocked.emit(target, false)
		HurtboxComponent.Result.PARRIED:
			hit_targets[target] = true
			if feedback:
				feedback.report_block(self, hurtbox, true)
			hit_blocked.emit(target, true)
