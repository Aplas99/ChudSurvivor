class_name BossHealthBar3D
extends Node3D

## World-space floating 3D Boss Health Bar anchored above a BossMonster3D.
## Features a dark obsidian backing, gold border, lagging damage-chunk drain bar,
## crimson fill bar, boss name label, and compact formatted HP (K / M / B).

@export var bar_width: float = 2.8
@export var bar_height: float = 0.24
@export var health: HealthComponent
@export var boss_name: String = "BOSS"

var _lag_ratio: float = 1.0
var _billboard_pivot: Node3D
var _fill_mesh: MeshInstance3D
var _lag_mesh: MeshInstance3D
var _name_label: Label3D
var _hp_label: Label3D


func _ready() -> void:
	_build_visuals()
	_sync_labels()


func configure(target_health: HealthComponent, display_name: String) -> void:
	health = target_health
	boss_name = display_name
	_lag_ratio = 1.0
	if _name_label:
		_name_label.text = boss_name
	_sync_labels()


func _process(delta: float) -> void:
	if not is_instance_valid(health) or health.is_dead():
		visible = false
		return
	visible = true

	var cam := get_viewport().get_camera_3d()
	if cam != null and _billboard_pivot != null:
		_billboard_pivot.global_basis = cam.global_basis

	var ratio := clampf(health.current_health / maxf(health.max_health, 1.0), 0.0, 1.0)
	if ratio > _lag_ratio:
		_lag_ratio = ratio
	else:
		_lag_ratio = move_toward(_lag_ratio, ratio, delta * 0.45)

	_update_bar_mesh(_fill_mesh, ratio, 0.02)
	_update_bar_mesh(_lag_mesh, _lag_ratio, 0.01)
	_sync_labels()


func _update_bar_mesh(mi: MeshInstance3D, ratio: float, z_offset: float) -> void:
	if mi == null:
		return
	var clamped := clampf(ratio, 0.0, 1.0)
	mi.visible = clamped > 0.0005
	var w := bar_width * clamped
	mi.scale = Vector3(maxf(w, 0.001), bar_height, 1.0)
	mi.position = Vector3(-bar_width * 0.5 + w * 0.5, 0.0, z_offset)


func _sync_labels() -> void:
	if _name_label:
		_name_label.text = boss_name
	if _hp_label and is_instance_valid(health):
		_hp_label.text = "%s / %s" % [
			CombatScaling.format_number(health.current_health),
			CombatScaling.format_number(health.max_health),
		]


func _build_visuals() -> void:
	_billboard_pivot = Node3D.new()
	_billboard_pivot.name = &"BillboardPivot"
	add_child(_billboard_pivot)

	var quad := QuadMesh.new()
	quad.size = Vector2.ONE

	# Gold outer frame
	var frame := MeshInstance3D.new()
	frame.mesh = quad
	frame.scale = Vector3(bar_width + 0.12, bar_height + 0.10, 1.0)
	frame.position = Vector3(0.0, 0.0, -0.01)
	frame.material_override = _make_unshaded_mat(Color(0.95, 0.74, 0.24, 0.92), 18)
	frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_billboard_pivot.add_child(frame)

	# Dark obsidian backing
	var bg := MeshInstance3D.new()
	bg.mesh = quad
	bg.scale = Vector3(bar_width + 0.04, bar_height + 0.03, 1.0)
	bg.position = Vector3(0.0, 0.0, 0.0)
	bg.material_override = _make_unshaded_mat(Color(0.06, 0.03, 0.08, 0.94), 19)
	bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_billboard_pivot.add_child(bg)

	# Lagging gold damage-drain trail
	_lag_mesh = MeshInstance3D.new()
	_lag_mesh.mesh = quad
	_lag_mesh.material_override = _make_unshaded_mat(Color(1.0, 0.86, 0.42, 0.95), 20)
	_lag_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_billboard_pivot.add_child(_lag_mesh)

	# Active crimson HP fill
	_fill_mesh = MeshInstance3D.new()
	_fill_mesh.mesh = quad
	_fill_mesh.material_override = _make_unshaded_mat(Color(0.92, 0.12, 0.18, 1.0), 21)
	_fill_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_billboard_pivot.add_child(_fill_mesh)

	_name_label = Label3D.new()
	_name_label.text = boss_name
	_name_label.position = Vector3(0.0, bar_height * 0.5 + 0.24, 0.03)
	_name_label.no_depth_test = true
	_name_label.render_priority = 22
	_name_label.font_size = 42
	_name_label.outline_size = 12
	_name_label.modulate = Color(1.0, 0.90, 0.62, 1.0)
	_name_label.outline_modulate = Color(0.06, 0.02, 0.05, 1.0)
	_name_label.pixel_size = 0.0052
	_billboard_pivot.add_child(_name_label)

	_hp_label = Label3D.new()
	_hp_label.position = Vector3(0.0, 0.0, 0.035)
	_hp_label.no_depth_test = true
	_hp_label.render_priority = 23
	_hp_label.font_size = 32
	_hp_label.outline_size = 10
	_hp_label.modulate = Color(1.0, 1.0, 1.0, 0.98)
	_hp_label.outline_modulate = Color(0.06, 0.02, 0.05, 1.0)
	_hp_label.pixel_size = 0.0044
	_billboard_pivot.add_child(_hp_label)


static func _make_unshaded_mat(col: Color, priority: int) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = priority
	mat.albedo_color = col
	return mat
