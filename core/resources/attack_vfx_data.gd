class_name AttackVfxData
extends Resource

## Base resource for modular 3D attack VFX attached to any AttackData.
## Subclasses (e.g. ElectricFinisherVfxData, and future Sprite Fusion 3D VFX
## ports like Fire, Ice, Holy Light, Poison) override the lifecycle hooks below.
## Keep implementations stateless because Resources are shared across actors.

## Optional tint override for the default HitSpark3D (alpha <= 0 uses default).
@export var hit_spark_tint: Color = Color(0.0, 0.0, 0.0, 0.0)
## Set true when on_attack_hit spawns its own full custom impact VFX.
@export var suppress_default_hit_spark: bool = false


## Called when the attack begins (frame 0). May return a spawned charge/telegraph
## Node handle that the attacker will pass to on_attack_trigger / on_attack_cancel.
func on_attack_start(
		_attacker: Node3D,
		_attack: Resource,
		_owner_time: TimeScaleComponent,
		_attack_speed_mult: float = 1.0
) -> Node:
	return null


## Called once at the attack's vfx_frame (defaults to startup_frames).
func on_attack_trigger(
		_attacker: Node3D,
		_attack: Resource,
		_owner_time: TimeScaleComponent,
		_start_handle: Node = null
) -> void:
	pass


## Called each time this attack's hitbox lands on a target.
func on_attack_hit(
		_attacker: Node3D,
		_target: Node,
		_contact_pos: Vector3,
		_attack: Resource,
		_owner_time: TimeScaleComponent
) -> void:
	pass


## Called if the attack is interrupted before trigger (dodge, hurt, block, death).
func on_attack_cancel(_attacker: Node3D, start_handle: Node) -> void:
	if is_instance_valid(start_handle):
		if start_handle.has_method(&"stop_now"):
			start_handle.call(&"stop_now")
		else:
			start_handle.queue_free()


static func resolve_world_parent(from: Node) -> Node:
	if from == null or not from.is_inside_tree():
		return null
	var scene := from.get_tree().current_scene
	return scene if scene else from.get_tree().root
