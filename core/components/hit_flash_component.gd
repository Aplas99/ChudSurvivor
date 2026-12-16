class_name HitFlashComponent
extends Node

## Native 3D hit flash using MeshInstance3D.material_overlay on every mesh
## under `target_root`. Runs on the owner's TimeScaleComponent so the flash
## holds at full strength through hit stop.

const FLASH_SHADER := preload("res://assets/shaders/hit_flash_3d.gdshader")

@export var hurtbox: HurtboxComponent
@export var target_root: Node3D
@export var flash_color: Color = Color.WHITE
@export var flash_duration: float = 0.14

var _material: ShaderMaterial
var _tween: Tween
var _time: TimeScaleComponent
var _meshes: Array[MeshInstance3D] = []
var _saved_overlays: Dictionary[int, Material] = {}


func _ready() -> void:
	_material = ShaderMaterial.new()
	_material.shader = FLASH_SHADER
	_material.set_shader_parameter(&"flash_color", flash_color)
	_material.set_shader_parameter(&"flash_amount", 0.0)
	if hurtbox:
		hurtbox.hurt.connect(_on_hurt)
	_refresh_meshes.call_deferred()


func flash(color: Color = Color(0.0, 0.0, 0.0, 0.0)) -> void:
	_refresh_meshes()
	if _tween:
		_tween.kill()
	_material.set_shader_parameter(&"flash_color", color if color.a > 0.0 else flash_color)
	_material.set_shader_parameter(&"flash_amount", 1.0)
	_apply_overlay(true)

	_tween = create_tween()
	_bind_time()
	if _time:
		_tween.set_speed_scale(_time.scale)
	_tween.tween_method(_set_amount, 1.0, 0.0, flash_duration) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	_tween.tween_callback(_apply_overlay.bind(false))


func _refresh_meshes() -> void:
	_meshes.clear()
	var root_node: Node = target_root if target_root else owner
	if root_node == null:
		return
	for child in root_node.find_children("*", "MeshInstance3D", true, false):
		if child is SlashEffect:
			continue
		_meshes.append(child as MeshInstance3D)


func _apply_overlay(enabled: bool) -> void:
	for mi in _meshes:
		if not is_instance_valid(mi):
			continue
		var mid := mi.get_instance_id()
		if enabled:
			if mi.material_overlay != _material:
				_saved_overlays[mid] = mi.material_overlay
			mi.material_overlay = _material
		else:
			if mi.material_overlay == _material:
				mi.material_overlay = _saved_overlays.get(mid, null)
			_saved_overlays.erase(mid)


func _bind_time() -> void:
	if _time or owner == null:
		return
	_time = TimeScaleComponent.find(owner)
	if _time:
		_time.scale_changed.connect(func(new_scale: float) -> void:
			if _tween:
				_tween.set_speed_scale(new_scale))


func _set_amount(amount: float) -> void:
	_material.set_shader_parameter(&"flash_amount", amount)


func _on_hurt(_hitbox: HitboxComponent) -> void:
	flash()
