class_name DamageNumber3D
extends Label3D

## Floating 3D billboard damage number: pops in, drifts up, and fades out.
## Automatically formats exponential damage numbers (12, 480, 14.5K, 2.40M, 1.25B)
## and escalates font size & color punch across K / M / B tiers.

const HEAVY_SIZE := 1.3
const NORMAL_COLOR := Color(1.0, 0.97, 0.9)
const HEAVY_COLOR := Color(1.0, 0.82, 0.28)
const THOUSAND_COLOR := Color(1.0, 0.72, 0.22)
const MILLION_COLOR := Color(1.0, 0.36, 0.68)
const BILLION_COLOR := Color(1.0, 0.16, 0.22)
const RISE := 0.85
const LIFETIME := 0.7


static func spawn(parent: Node, at: Vector3, amount: float, impact_size: float = 1.0) -> DamageNumber3D:
	var label := DamageNumber3D.new()
	var heavy := impact_size >= HEAVY_SIZE
	label.text = CombatScaling.format_number(amount)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.render_priority = 20
	label.outline_size = 14
	label.outline_modulate = Color(0.08, 0.02, 0.04, 1.0)

	var tier_scale := 1.0
	if amount >= 1_000_000_000.0:
		label.font_size = 76
		label.modulate = BILLION_COLOR
		label.outline_modulate = Color(1.0, 0.86, 0.25, 1.0)
		tier_scale = 1.45
	elif amount >= 1_000_000.0:
		label.font_size = 66
		label.modulate = MILLION_COLOR
		tier_scale = 1.28
	elif amount >= 10_000.0:
		label.font_size = 58
		label.modulate = THOUSAND_COLOR
		tier_scale = 1.12
	else:
		label.font_size = 56 if heavy else 44
		label.modulate = HEAVY_COLOR if heavy else NORMAL_COLOR

	label.pixel_size = 0.0055 * clampf(impact_size, 0.85, 1.55) * tier_scale
	parent.add_child(label)
	label._start(at, tier_scale)
	return label


func _start(at: Vector3, tier_scale: float = 1.0) -> void:
	global_position = at + Vector3(randf_range(-0.22, 0.22), 0.35, randf_range(-0.22, 0.22))
	scale = Vector3.ONE * (1.65 * clampf(tier_scale, 1.0, 1.35))

	var rise_dist := RISE * (1.0 + (tier_scale - 1.0) * 0.5)
	var life := LIFETIME * (1.0 + (tier_scale - 1.0) * 0.35)
	var tween := create_tween()
	tween.tween_property(self, ^"scale", Vector3.ONE, 0.14) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(self, ^"global_position:y", global_position.y + rise_dist, life) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(self, ^"modulate:a", 0.0, life * 0.35) \
		.set_delay(life * 0.65)
	tween.parallel().tween_property(self, ^"outline_modulate:a", 0.0, life * 0.35) \
		.set_delay(life * 0.65)
	tween.tween_callback(queue_free)
