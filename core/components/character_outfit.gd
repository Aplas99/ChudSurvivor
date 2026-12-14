class_name CharacterOutfit
extends Node3D

## Put on the root of an outfit scene from "Modular Character Outfits -
## Fantasy" (or any skinned clothing made for the Universal Base Character
## rig), instanced next to the character's body.
##
## At startup it:
##  1. Moves every outfit mesh onto `target_skeleton`, so the clothes follow
##     the character's animation. The outfit must be imported with the same
##     retarget bone map as the body (same "GeneralSkeleton" bone names and
##     rests); its own skeleton is then dropped.
##  2. Trims the base body down to its head (triangles skinned to
##     `body_keep_bones`). The kit's readme: with clothing, only the base head
##     is needed; the full body clips through the outfit.
##
## Individual pieces can be hidden through `hidden_parts`. The hood is
## toggled separately with `hood_up`, which swaps it with the hair.

@export var target_skeleton: Skeleton3D
## Name of the base body's MeshInstance3D under target_skeleton.
@export var body_mesh_name: StringName = &"Superhero_Female"
## Bones whose skinned triangles are kept on the body. Everything else is
## covered by the outfit (which brings its own hands).
@export var body_keep_bones: Array[StringName] = [&"Head", &"Neck"]
## Outfit MeshInstance3D names to always hide.
@export var hidden_parts: Array[StringName] = []

@export_group("Hood")
## Hood on (hair hidden, so it doesn't clip) or off (hair shown).
@export var hood_up := false:
	set(value):
		hood_up = value
		_update_hood()
@export var hood_part: StringName = &"Female_Ranger_Head_Hood"
## Hidden while the hood is up.
@export var hair: Node3D

## Outfit meshes by name, once moved onto the target skeleton.
var _parts: Dictionary[StringName, MeshInstance3D] = {}


func _ready() -> void:
	_update_hood()
	# Reparenting is not allowed while the parent is still setting up children.
	_apply.call_deferred()


func toggle_hood() -> void:
	hood_up = not hood_up


func _update_hood() -> void:
	if hair:
		hair.visible = not hood_up
	var hood: MeshInstance3D = _parts.get(hood_part)
	if hood:
		hood.visible = hood_up and not hidden_parts.has(hood_part)


func _apply() -> void:
	if target_skeleton == null:
		push_warning("%s: no target_skeleton set." % name)
		return

	var own_skeletons: Array[Node] = find_children("*", "Skeleton3D", true, false)
	for node in find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		var local := mesh_instance.transform
		mesh_instance.reparent(target_skeleton, false)
		mesh_instance.transform = local
		mesh_instance.skeleton = mesh_instance.get_path_to(target_skeleton)
		mesh_instance.visible = not hidden_parts.has(StringName(mesh_instance.name))
		_parts[StringName(mesh_instance.name)] = mesh_instance
	for skeleton in own_skeletons:
		skeleton.queue_free()
	_update_hood()

	var body := target_skeleton.find_child(body_mesh_name, false, false) as MeshInstance3D
	if body == null:
		push_warning("%s: body mesh '%s' not found on %s." % [name, body_mesh_name, target_skeleton.name])
		return
	body.mesh = _trim_to_bones(body, body_keep_bones)


## Surface format bits carried over when rebuilding a trimmed surface: the
## custom channel formats and the 8-bone-weights flag.
const _PRESERVED_FORMAT_FLAGS := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS \
	| (Mesh.ARRAY_FORMAT_CUSTOM_MASK << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) \
	| (Mesh.ARRAY_FORMAT_CUSTOM_MASK << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) \
	| (Mesh.ARRAY_FORMAT_CUSTOM_MASK << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT) \
	| (Mesh.ARRAY_FORMAT_CUSTOM_MASK << Mesh.ARRAY_FORMAT_CUSTOM3_SHIFT)


## A copy of `body`'s mesh keeping only the triangles whose three vertices are
## mostly skinned to one of `bones`.
static func _trim_to_bones(body: MeshInstance3D, bones: Array[StringName]) -> ArrayMesh:
	var source := body.mesh as ArrayMesh
	var skin := body.skin
	# Vertex bone indices are skin bind indices.
	var keep_binds: Dictionary[int, bool] = {}
	var skeleton := body.get_node_or_null(body.skeleton) as Skeleton3D
	for i in skin.get_bind_count():
		var bone_name := skin.get_bind_name(i)
		if bone_name.is_empty() and skeleton:
			bone_name = skeleton.get_bone_name(skin.get_bind_bone(i))
		if bones.has(bone_name):
			keep_binds[i] = true

	var trimmed := ArrayMesh.new()
	trimmed.blend_shape_mode = source.blend_shape_mode
	for i in source.get_blend_shape_count():
		trimmed.add_blend_shape(source.get_blend_shape_name(i))

	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var format := source.surface_get_format(surface)
		var influences := 8 if format & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS else 4
		var vertex_bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]

		var kept := PackedInt32Array()
		for t in range(0, indices.size(), 3):
			if _is_kept(indices[t], vertex_bones, weights, influences, keep_binds) \
					and _is_kept(indices[t + 1], vertex_bones, weights, influences, keep_binds) \
					and _is_kept(indices[t + 2], vertex_bones, weights, influences, keep_binds):
				kept.append(indices[t])
				kept.append(indices[t + 1])
				kept.append(indices[t + 2])
		if kept.is_empty():
			continue
		arrays[Mesh.ARRAY_INDEX] = kept
		# Vertex arrays are left whole; unreferenced vertices cost little.
		# The custom channel formats must be passed back in: the kit's meshes
		# carry extra UV/colour sets in CUSTOM0-3, and without their format
		# flags the surface is rejected.
		var surface_count := trimmed.get_surface_count()
		trimmed.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays,
			source.surface_get_blend_shape_arrays(surface), {}, format & _PRESERVED_FORMAT_FLAGS)
		if trimmed.get_surface_count() == surface_count:
			continue
		var material := source.surface_get_material(surface)
		if material == null:
			material = body.get_surface_override_material(surface)
		trimmed.surface_set_material(surface_count, material)

	if trimmed.get_surface_count() == 0:
		push_warning("%s: trimming '%s' to %s left nothing; keeping the full body." \
			% [body.name, source.resource_name, bones])
		return source
	return trimmed


static func _is_kept(vertex: int, vertex_bones: PackedInt32Array, weights: PackedFloat32Array,
		influences: int, keep_binds: Dictionary[int, bool]) -> bool:
	var best := -1
	var best_weight := -1.0
	for k in influences:
		var weight := weights[vertex * influences + k]
		if weight > best_weight:
			best_weight = weight
			best = vertex_bones[vertex * influences + k]
	return keep_binds.has(best)
