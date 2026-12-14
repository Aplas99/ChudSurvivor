@tool
class_name HandGrip
extends Node3D

## Put on a weapon under a BoneAttachment3D on a hand bone. Places the weapon in
## the fist using the skeleton's rest pose, so it works whatever the bone axes:
##   blade (+Y) along the knuckle line, little finger -> index finger
##   edge  (+Z) toward the fingers
##   grip  (origin) between wrist and knuckles
## Weapons are expected to follow tools/export_weapon_mesh.py's convention.

@export var hand_bone: StringName = &"RightHand"
@export var index_bone: StringName = &"RightIndexProximal"
@export var middle_bone: StringName = &"RightMiddleProximal"
@export var little_bone: StringName = &"RightLittleProximal"
## 0 = wrist, 1 = knuckles.
@export_range(0.0, 1.5) var grip_position := 0.55:
	set(value):
		grip_position = value
		_apply()
## Point the blade out of the pinky side instead (reverse grip).
@export var reverse_grip := false:
	set(value):
		reverse_grip = value
		_apply()
## Fine-tuning rotation in degrees, applied in the weapon's own space.
@export var rotation_offset := Vector3.ZERO:
	set(value):
		rotation_offset = value
		_apply()


func _ready() -> void:
	_apply.call_deferred()


func _apply() -> void:
	if not is_inside_tree():
		return
	var parent_attach := get_parent() as BoneAttachment3D
	var skeleton: Skeleton3D = null
	if parent_attach and parent_attach.use_external_skeleton:
		skeleton = parent_attach.get_node_or_null(parent_attach.external_skeleton) as Skeleton3D
	else:
		skeleton = get_parent().get_parent() as Skeleton3D
	if skeleton == null:
		push_warning("%s: expected parent BoneAttachment3D under or pointing to a Skeleton3D." % name)
		return

	var bones: Array[int] = []
	for bone_name in [hand_bone, index_bone, middle_bone, little_bone]:
		var bone := skeleton.find_bone(bone_name)
		if bone == -1:
			push_warning("%s: bone '%s' not found." % [name, bone_name])
			return
		bones.append(bone)

	var hand := skeleton.get_bone_global_rest(bones[0])
	var index := skeleton.get_bone_global_rest(bones[1]).origin
	var middle := skeleton.get_bone_global_rest(bones[2]).origin
	var little := skeleton.get_bone_global_rest(bones[3]).origin

	var blade := (index - little).normalized()
	if reverse_grip:
		blade = -blade
	var fingers := middle - hand.origin
	var edge := (fingers - blade * fingers.dot(blade)).normalized()

	var grip_basis := Basis(blade.cross(edge), blade, edge)
	grip_basis *= Basis.from_euler(rotation_offset * (PI / 180.0))
	var grip := Transform3D(grip_basis, hand.origin.lerp(middle, grip_position))

	transform = hand.affine_inverse() * grip
