class_name DamageNumber3D
extends Label3D

## Floating 3D billboard damage number: pops in, drifts up, and fades out.
## Heavy hits (impact_size >= HEAVY_SIZE) render larger and in gold.

const HEAVY_SIZE := 1.3
const NORMAL_COLOR := Color(1.0, 0.97, 0.9)
const HEAVY_COLOR := Color(1.0, 0.8, 0.28)
const RISE := 0.85
const LIFETIME := 0.7


static func spawn(parent: Node, at: Vector3, amount: float, impact_size: float = 1.0) -> DamageNumber3D:
	var label := DamageNumber3D.new()
	var heavy := impact_size >= HEAVY_SIZE
	label.text = str(roundi(amount))
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.render_priority = 20
	label.font_size = 56 if heavy else 44
	label.outline_size = 14
	label.modulate = HEAVY_COLOR if heavy else NORMAL_COLOR
	label.outline_modulate = Color(0.08, 0.02, 0.04, 1.0)
	label.pixel_size = 0.0055 * clampf(impact_size, 0.85, 1.5)
	parent.add_child(label)
	label._start(at)
	return label


func _start(at: Vector3) -> void:
	global_position = at + Vector3(randf_range(-0.22, 0.22), 0.35, randf_range(-0.22, 0.22))
	scale = Vector3.ONE * 1.65

	var tween := create_tween()
	tween.tween_property(self, ^"scale", Vector3.ONE, 0.12) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(self, ^"global_position:y", global_position.y + RISE, LIFETIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(self, ^"modulate:a", 0.0, LIFETIME * 0.35) \
		.set_delay(LIFETIME * 0.65)
	tween.parallel().tween_property(self, ^"outline_modulate:a", 0.0, LIFETIME * 0.35) \
		.set_delay(LIFETIME * 0.65)
	tween.tween_callback(queue_free)
