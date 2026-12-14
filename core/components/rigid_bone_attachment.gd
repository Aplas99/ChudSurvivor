class_name RigidBoneAttachment
extends Node3D

## Put on the root of an unskinned accessory that was modelled in the
## character's rest pose (e.g. hair from the "Origin at 0" folder).
## At startup it moves under a BoneAttachment3D on `bone_name`, offset by the
## bone's inverse rest transform, so it lines up and follows that bone rigidly.

@export var target_skeleton: Skeleton3D
@export var bone_name: StringName = &"Head"


func _ready() -> void:
	# Reparenting is not allowed while the parent is still setting up children.
	_attach.call_deferred()


func _attach() -> void:
	if target_skeleton == null:
		target_skeleton = _find_sibling_skeleton()
	if target_skeleton == null:
		push_warning("%s: no target_skeleton set and none found next to it." % name)
		return

	var bone := target_skeleton.find_bone(bone_name)
	if bone == -1:
		push_warning("%s: bone '%s' not found on %s." % [name, bone_name, target_skeleton.name])
		return

	var attachment := BoneAttachment3D.new()
	attachment.name = "%sAttachment" % name
	attachment.bone_name = bone_name
	target_skeleton.add_child(attachment)

	reparent(attachment, false)
	transform = _get_bind_pose(bone)


## Fallback: the first visible Skeleton3D among this node's siblings, so the
## path survives importer renames (e.g. "Skeleton3D" -> "GeneralSkeleton").
func _find_sibling_skeleton() -> Skeleton3D:
	for node in get_parent().find_children("*", "Skeleton3D", true, false):
		if node != self and not is_ancestor_of(node) and (node as Skeleton3D).is_visible_in_tree():
			return node
	return null


## The transform from model space into the bone's space, as used by the body's
## own skinned mesh. Import-time retargeting can change bone rests, so the skin's
## bind pose is the reliable reference; the rest pose is only a fallback.
func _get_bind_pose(bone: int) -> Transform3D:
	for node in target_skeleton.find_children("*", "MeshInstance3D", true, false):
		var skin := (node as MeshInstance3D).skin
		if skin == null:
			continue
		for i in skin.get_bind_count():
			if skin.get_bind_name(i) == bone_name or skin.get_bind_bone(i) == bone:
				return skin.get_bind_pose(i)
	return target_skeleton.get_bone_global_rest(bone).affine_inverse()
