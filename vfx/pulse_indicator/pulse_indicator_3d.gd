class_name PulseIndicator3D
extends Node3D

## Native 3D defensive success pulse: bright core flash, two expanding HDR
## rings, and a floating billboard label ("PARRY", "PERFECT").

const LIFETIME := 0.45
const RISE := 0.65

const PERFECT_DODGE_COLOR := Color(1.2, 2.6, 3.4)
const PARRY_COLOR := Color(3.6, 2.6, 0.9)
const HEAL_COLOR := Color(1.0, 3.0, 1.4)
const MANA_COLOR := Color(1.2, 1.6, 3.6)

var _color: Color = Color.WHITE
var _radius: float = 1.2
var _age: float = 0.0

var _outer_ring: MeshInstance3D
var _outer_mat: StandardMaterial3D
var _inner_ring: MeshInstance3D
var _inner_mat: StandardMaterial3D
var _core: MeshInstance3D
var _core_mat: StandardMaterial3D


static func spawn(
		parent: Node,
		at: Vector3,
		color: Color,
		text: String = "",
		radius: float = 1.25
) -> PulseIndicator3D:
	var pulse := PulseIndicator3D.new()
	pulse._color = color
	pulse._radius = radius
	parent.add_child(pulse)
	pulse.global_position = at
	if not text.is_empty():
		pulse._add_label(text)
	return pulse


func _ready() -> void:
	_core = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.28
	sphere.height = 0.56
	_core.mesh = sphere
	_core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_core_mat = _make_mat(_color)
	_core.material_override = _core_mat
	add_child(_core)

	_outer_ring = _make_ring(0.92, 1.0, _color)
	_outer_mat = _outer_ring.material_override as StandardMaterial3D
	add_child(_outer_ring)

	_inner_ring = _make_ring(0.55, 0.62, _color)
	_inner_mat = _inner_ring.material_override as StandardMaterial3D
	add_child(_inner_ring)


func _process(delta: float) -> void:
	_age += delta
	if _age >= LIFETIME:
		queue_free()
		return
	var t := clampf(_age / LIFETIME, 0.0, 1.0)
	var fade := 1.0 - t

	var core_alpha := clampf(1.0 - t * 3.0, 0.0, 1.0)
	_core.visible = core_alpha > 0.01
	_core.scale = Vector3.ONE * maxf(1.0 - t, 0.05) * _radius
	_core_mat.albedo_color.a = core_alpha

	var outer_s := maxf(ease(t, 0.3) * _radius, 0.05)
	_outer_ring.scale = Vector3(outer_s, outer_s, outer_s)
	_outer_mat.albedo_color.a = fade

	var inner_s := maxf(ease(t, 0.5) * _radius, 0.05)
	_inner_ring.scale = Vector3(inner_s, inner_s, inner_s)
	_inner_mat.albedo_color.a = fade * 0.7


func _add_label(text: String) -> void:
	var label := Label3D.new()
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.render_priority = 25
	label.font_size = 50
	label.outline_size = 14
	label.pixel_size = 0.0055
	label.modulate = Color(minf(_color.r, 1.0), minf(_color.g, 1.0), minf(_color.b, 1.0), 1.0)
	label.outline_modulate = Color(0.05, 0.03, 0.06, 1.0)
	label.position = Vector3(0.0, 0.65, 0.0)
	label.scale = Vector3.ONE * 1.55
	add_child(label)

	var tween := label.create_tween()
	tween.tween_property(label, ^"scale", Vector3.ONE, 0.1) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(label, ^"position:y", label.position.y + RISE, LIFETIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(label, ^"modulate:a", 0.0, LIFETIME * 0.4) \
		.set_delay(LIFETIME * 0.6)
	tween.parallel().tween_property(label, ^"outline_modulate:a", 0.0, LIFETIME * 0.4) \
		.set_delay(LIFETIME * 0.6)


func _make_ring(inner_r: float, outer_r: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = inner_r
	torus.outer_radius = outer_r
	torus.rings = 32
	torus.ring_segments = 8
	mi.mesh = torus
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.material_override = _make_mat(color)
	return mi


func _make_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.albedo_color = color
	return mat
