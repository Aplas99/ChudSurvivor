class_name ComboFinisherRegistry
extends RefCounted

## Data-driven registry for swappable Combo 3 Finishers unlocked by cards.
## Returns a non-mutating duplicated AttackData built on top of the weapon's
## baseline Combo 3 (so swapping finishers mid-run never mutates sword.tres).
##
## Supported IDs:
##   - &"" (empty)        -> Baseline Heavy Physical Cleave (still triggers Shatter)
##   - &"lightning_strike" -> ElectricFinisherVfxData + Shock + chain bounces + Plasma
##   - &"frost_nova"       -> FrostNovaFinisherVfxData + AoE Chill/Freeze burst
##   - &"flame_slam"       -> FlameSlamFinisherVfxData + Burn ground slam + DoT spread
##   - &"venom_rend"       -> VenomRendFinisherVfxData + Poison/Shadow wave + tendrils

static var _vfx_cache: Dictionary[StringName, AttackVfxData] = {}
static var _gradient_cache: Dictionary[StringName, Gradient] = {}


static func get_finisher_for_element(element: StringName) -> StringName:
	match element:
		&"lightning":
			return &"lightning_strike"
		&"frost":
			return &"frost_nova"
		&"fire":
			return &"flame_slam"
		&"poison":
			return &"venom_rend"
	return &""


static func get_element_display_name(element: StringName) -> String:
	match element:
		&"lightning":
			return "Lightning"
		&"frost":
			return "Frost"
		&"fire":
			return "Fire"
		&"poison":
			return "Poison / Shadow"
	return "Physical"


static func get_element_spark_tint(element: StringName) -> Color:
	match element:
		&"lightning":
			return Color(1.2, 2.5, 4.0, 1.0)
		&"frost":
			return Color(0.95, 2.5, 3.8, 1.0)
		&"fire":
			return Color(3.6, 1.45, 0.35, 1.0)
		&"poison":
			return Color(0.65, 3.2, 1.1, 1.0)
	return Color(0.0, 0.0, 0.0, 0.0)


static func get_display_name(finisher_id: StringName) -> String:
	match finisher_id:
		&"lightning_strike":
			return "Lightning Strike"
		&"frost_nova":
			return "Frost Nova"
		&"flame_slam":
			return "Flame Slam"
		&"venom_rend":
			return "Venom Rend"
	return "Physical Cleave"


static func get_vfx_for(finisher_id: StringName) -> AttackVfxData:
	if finisher_id.is_empty():
		return null
	if _vfx_cache.has(finisher_id):
		return _vfx_cache[finisher_id]

	var vfx: AttackVfxData = null
	match finisher_id:
		&"lightning_strike":
			var elec := ElectricFinisherVfxData.new()
			elec.ring_radius = 3.2
			elec.scorch_radius = 1.6
			elec.spark_count = 52
			elec.bolt_half_width = 0.14
			elec.intensity_scale = 1.25
			elec.trigger_screen_shake = 0.42
			vfx = elec
		&"frost_nova":
			vfx = FrostNovaFinisherVfxData.new()
		&"flame_slam":
			vfx = FlameSlamFinisherVfxData.new()
		&"venom_rend":
			vfx = VenomRendFinisherVfxData.new()

	if vfx != null:
		_vfx_cache[finisher_id] = vfx
	return vfx


static func get_slash_gradient(finisher_id: StringName) -> Gradient:
	if finisher_id.is_empty():
		return null
	if _gradient_cache.has(finisher_id):
		return _gradient_cache[finisher_id]

	var g := Gradient.new()
	match finisher_id:
		&"lightning_strike":
			g.offsets = PackedFloat32Array([0.0, 0.28, 0.65, 1.0])
			g.colors = PackedColorArray([
				Color(0.278, 0.20, 0.769, 0.0),
				Color(0.369, 0.69, 1.0, 0.85),
				Color(0.639, 0.863, 1.0, 0.98),
				Color(1.0, 1.0, 1.0, 1.0),
			])
		&"frost_nova":
			g.offsets = PackedFloat32Array([0.0, 0.28, 0.68, 1.0])
			g.colors = PackedColorArray([
				Color(0.16, 0.46, 0.82, 0.0),
				Color(0.45, 0.84, 1.0, 0.86),
				Color(0.78, 0.96, 1.0, 0.98),
				Color(1.0, 1.0, 1.0, 1.0),
			])
		&"flame_slam":
			g.offsets = PackedFloat32Array([0.0, 0.26, 0.64, 1.0])
			g.colors = PackedColorArray([
				Color(0.62, 0.10, 0.04, 0.0),
				Color(0.98, 0.36, 0.08, 0.88),
				Color(1.0, 0.78, 0.22, 0.98),
				Color(1.0, 0.98, 0.84, 1.0),
			])
		&"venom_rend":
			g.offsets = PackedFloat32Array([0.0, 0.28, 0.68, 1.0])
			g.colors = PackedColorArray([
				Color(0.18, 0.06, 0.28, 0.0),
				Color(0.12, 0.62, 0.32, 0.86),
				Color(0.32, 0.96, 0.54, 0.98),
				Color(0.84, 1.0, 0.88, 1.0),
			])
		_:
			return null

	_gradient_cache[finisher_id] = g
	return g


## Produces an elementally infused AttackData (for Combo 1/2 & Sword Dash)
## without mutating `base_attack`. Applies element slash tint and status buildup.
static func build_infused_attack(base_attack: AttackData, element: StringName) -> AttackData:
	if base_attack == null or element.is_empty() or element == &"physical":
		return base_attack

	var copy := base_attack.duplicate(false) as AttackData
	copy.element = element
	copy.status_element = element
	match element:
		&"lightning":
			copy.status_amount = 25.0
		&"frost":
			copy.status_amount = 35.0
		&"fire":
			copy.status_amount = 1.0
		&"poison":
			copy.status_amount = 1.0
		_:
			copy.status_amount = 25.0

	if base_attack.slash != null:
		var fin_id := get_finisher_for_element(element)
		var slash_grad := get_slash_gradient(fin_id)
		if slash_grad != null:
			var slash_copy := base_attack.slash.duplicate(false) as SlashData
			slash_copy.gradient = slash_grad
			copy.slash = slash_copy

	return copy


## Produces a Combo 3 AttackData configured for `finisher_id` without mutating `base_attack`.
static func build_override_attack(base_attack: AttackData, finisher_id: StringName) -> AttackData:
	if base_attack == null or finisher_id.is_empty():
		return base_attack

	var vfx := get_vfx_for(finisher_id)
	if vfx == null:
		return base_attack

	var copy := base_attack.duplicate(false) as AttackData
	copy.vfx = vfx
	copy.is_heavy_finisher = true

	if base_attack.slash != null:
		var slash_grad := get_slash_gradient(finisher_id)
		if slash_grad != null:
			var slash_copy := base_attack.slash.duplicate(false) as SlashData
			slash_copy.gradient = slash_grad
			copy.slash = slash_copy

	match finisher_id:
		&"lightning_strike":
			copy.element = &"physical"
			copy.status_element = &"lightning"
			copy.status_amount = 50.0
		&"frost_nova":
			copy.element = &"frost"
			copy.status_element = &"frost"
			copy.status_amount = 75.0
		&"flame_slam":
			copy.element = &"fire"
			copy.status_element = &"fire"
			copy.status_amount = 2.0
		&"venom_rend":
			copy.element = &"poison"
			copy.status_element = &"poison"
			copy.status_amount = 2.0

	return copy
