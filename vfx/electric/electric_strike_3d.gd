class_name ElectricStrike3D
extends Node3D

## 3D sky-to-ground electric finisher strike built directly from Sprite Fusion's
## `strike()` and `impact()` pixel VFX algorithms:
## - Primary + secondary forked 3D sky bolts with Sprite Fusion's 5-beat strobe
##   cadence (`1.0 -> 0.55 -> 0.95 -> 0.4 -> 0.7`) and Phase 4 dotted afterglow.
## - Layered HDR impact flash orb (`V[5]` indigo -> `V[2]` cyan -> `V[0]` white).
## - Expanding Bayer-dithered cyan/cobalt ground shockwave ring.
## - Radial 7-bolt electric impact star + skittering ground crawl arcs.
## - Mixed bouncing PLASMA (cyan) and SPARKS (amber) streaks + violet smoke +
##   cooling incandescent-to-soot ground scorch disc + dynamic OmniLight3D.

const RING_SHADER: Shader = preload("res://vfx/electric/electric_ring.gdshader")
const SCORCH_SHADER: Shader = preload("res://vfx/electric/electric_scorch.gdshader")

const COLOR_CORE := Color(3.2, 3.5, 4.0, 0.95)
const COLOR_MID := Color(1.1, 2.2, 3.4, 0.78)
const COLOR_OUTER := Color(0.36, 0.25, 1.35, 0.58)

class StrokeEntry extends RefCounted:
	var trigger_time: float
	var strength: float
	var mesh_instance: MeshInstance3D
	var mat: ShaderMaterial
	var struck: bool = false

class CrawlArc extends RefCounted:
	var mesh_instance: MeshInstance3D
	var mat: ShaderMaterial
	var spawn_time: float
	var lifetime: float

var sky_height: float = 8.5
var stroke_count: int = 2
var ring_radius: float = 2.6
var scorch_radius: float = 1.6
var spark_count: int = 34
var bolt_half_width: float = 0.14
var intensity_scale: float = 1.0
var owner_time: TimeScaleComponent
var _spawn_pos: Vector3 = Vector3.ZERO

var _elapsed: float = 0.0
var _strokes: Array[StrokeEntry] = []
var _crawls: Array[CrawlArc] = []
var _star_mesh: MeshInstance3D
var _star_mat: ShaderMaterial
var _star_step: int = -1
var _core_outer: MeshInstance3D
var _core_mid: MeshInstance3D
var _core_inner: MeshInstance3D
var _ring_mesh: MeshInstance3D
var _ring_mat: ShaderMaterial
var _scorch_mesh: MeshInstance3D
var _scorch_mat: ShaderMaterial
var _light: OmniLight3D
var _particles: ElectricParticles3D
var _last_struck: int = -1
var _max_duration: float = 2.35


static func spawn(
		parent: Node,
		ground_pos: Vector3,
		config: Dictionary = {},
		time_comp: TimeScaleComponent = null
) -> ElectricStrike3D:
	var fx := ElectricStrike3D.new()
	fx.sky_height = float(config.get("sky_height", 8.5))
	fx.stroke_count = clampi(int(config.get("stroke_count", 2)), 1, 3)
	fx.ring_radius = float(config.get("ring_radius", 2.6))
	fx.scorch_radius = float(config.get("scorch_radius", 1.6))
	fx.spark_count = int(config.get("spark_count", 34))
	fx.bolt_half_width = float(config.get("bolt_half_width", 0.14))
	fx.intensity_scale = float(config.get("intensity_scale", 1.0))
	fx.owner_time = time_comp
	fx._spawn_pos = ground_pos
	parent.add_child(fx)
	fx.global_position = ground_pos
	return fx


func _ready() -> void:
	global_position = _spawn_pos
	_particles = ElectricParticles3D.new()
	_particles.ground_y = global_position.y
	add_child(_particles)

	_build_strokes()
	_build_core_flash()
	_build_ring()
	_build_scorch()
	_build_star_holder()
	_build_light()

	# Trigger stroke 0 immediately on impact frame!
	_fire_stroke(0)
	_update_visuals(0.0)


func _process(delta: float) -> void:
	var dt := delta
	if is_instance_valid(owner_time):
		dt *= owner_time.scale
	_elapsed += dt
	_particles.step(dt)

	for i in _strokes.size():
		if not _strokes[i].struck and _elapsed >= _strokes[i].trigger_time:
			_fire_stroke(i)

	_update_visuals(dt)

	if _elapsed >= _max_duration and not _particles.has_active_particles() and _crawls.is_empty():
		queue_free()


func _build_strokes() -> void:
	# Timings condensed from Sprite Fusion's strike() for crisp melee action feel:
	# primary slam immediately at t=0.0, rapid crackling re-strike at t=0.22, optional echo at t=0.44.
	var specs: Array[Dictionary] = [
		{"t": 0.0, "k": 1.0, "ox": 0.85, "oz": -0.45, "jag": 0.20, "forks": 0.78},
		{"t": 0.22, "k": 0.82, "ox": -0.65, "oz": 0.4, "jag": 0.22, "forks": 0.6},
		{"t": 0.44, "k": 0.55, "ox": 0.35, "oz": 0.25, "jag": 0.25, "forks": 0.42},
	]
	for i in stroke_count:
		var sp := specs[i]
		var top_pt := Vector3(float(sp["ox"]), sky_height, float(sp["oz"]))
		var bot_pt := Vector3(randf_range(-0.08, 0.08), 0.04, randf_range(-0.08, 0.08))
		var paths := ElectricBoltMesh.generate_bolt(
			top_pt, bot_pt, float(sp["jag"]), float(sp["forks"]), 1.0, 0, 2
		)
		var mi := MeshInstance3D.new()
		mi.mesh = ElectricBoltMesh.build_mesh(paths, bolt_half_width * (1.0 if i == 0 else 0.84))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		var mat := ElectricBoltMesh.make_bolt_material()
		mi.material_override = mat
		add_child(mi)

		var entry := StrokeEntry.new()
		entry.trigger_time = float(sp["t"])
		entry.strength = float(sp["k"]) * intensity_scale
		entry.mesh_instance = mi
		entry.mat = mat
		_strokes.append(entry)


func _build_core_flash() -> void:
	_core_outer = _make_orb(0.30, COLOR_OUTER)
	_core_mid = _make_orb(0.20, COLOR_MID)
	_core_inner = _make_orb(0.11, COLOR_CORE)
	for orb in [_core_outer, _core_mid, _core_inner]:
		orb.position = Vector3(0.0, 0.14, 0.0)
		add_child(orb)


func _make_orb(radius: float, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 12
	sphere.rings = 6
	mi.mesh = sphere
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = col
	mi.material_override = mat
	return mi


func _build_ring() -> void:
	_ring_mesh = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(ring_radius * 2.0, ring_radius * 2.0)
	_ring_mesh.mesh = quad
	_ring_mesh.rotation.x = -PI * 0.5
	_ring_mesh.position = Vector3(0.0, 0.09, 0.0)
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = RING_SHADER
	_ring_mesh.material_override = _ring_mat
	add_child(_ring_mesh)


func _build_scorch() -> void:
	_scorch_mesh = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(scorch_radius * 2.0, scorch_radius * 2.0)
	_scorch_mesh.mesh = quad
	_scorch_mesh.rotation.x = -PI * 0.5
	_scorch_mesh.position = Vector3(0.0, 0.03, 0.0)
	_scorch_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_scorch_mat = ShaderMaterial.new()
	_scorch_mat.shader = SCORCH_SHADER
	_scorch_mat.set_shader_parameter(&"seed", randf() * 50.0)
	_scorch_mesh.material_override = _scorch_mat
	add_child(_scorch_mesh)


func _build_star_holder() -> void:
	_star_mesh = MeshInstance3D.new()
	_star_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_star_mat = ElectricBoltMesh.make_bolt_material()
	_star_mesh.material_override = _star_mat
	add_child(_star_mesh)


func _build_light() -> void:
	_light = OmniLight3D.new()
	_light.position = Vector3(0.0, 1.3, 0.0)
	_light.light_color = Color(0.45, 0.72, 1.0)
	_light.light_energy = 4.0 * intensity_scale
	_light.light_specular = 0.18
	_light.omni_range = 8.5
	_light.omni_attenuation = 1.4
	_light.shadow_enabled = false
	add_child(_light)


func _fire_stroke(index: int) -> void:
	var s := _strokes[index]
	s.struck = true
	_last_struck = index
	var k := s.strength

	# Spawn mixed PLASMA (2/3) and hot amber SPARKS (1/3), matching lightning.ts line 87.
	var count := maxi(int(round(spark_count * (1.0 if index == 0 else 0.55))), 8)
	for j in count:
		var azim := randf_range(0.0, TAU)
		var elev := randf_range(0.22, 1.25)
		var spd := randf_range(3.2, 9.2) * clampf(k, 0.6, 1.35)
		var vel := Vector3(
			cos(azim) * cos(elev) * spd,
			sin(elev) * spd,
			sin(azim) * cos(elev) * spd
		)
		var is_plasma := (j % 3) != 0
		_particles.spawn_spark(
			global_position + Vector3(randf_range(-0.15, 0.15), 0.1, randf_range(-0.15, 0.15)),
			vel,
			randf_range(0.22, 0.62),
			is_plasma
		)

	# Violet-tinted rising smoke & low ground dust puffs.
	var smoke_n := 4 if index == 0 else 2
	for j in smoke_n:
		_particles.spawn_smoke(
			global_position + Vector3(randf_range(-0.35, 0.35), 0.18, randf_range(-0.35, 0.35)),
			Vector3(randf_range(-0.6, 0.6), randf_range(0.7, 1.5), randf_range(-0.6, 0.6)),
			randf_range(0.9, 1.6),
			randf_range(0.26, 0.45)
		)
	if index == 0:
		for j in 6:
			var a := randf_range(0.0, TAU)
			var spd := randf_range(1.4, 3.6)
			_particles.spawn_dust(
				global_position + Vector3(cos(a) * 0.2, 0.08, sin(a) * 0.2),
				Vector3(cos(a) * spd, randf_range(0.2, 0.75), sin(a) * spd),
				randf_range(0.28, 0.52),
				randf_range(0.18, 0.34)
			)


func _strobe_envelope(age: float) -> float:
	# Exact 5-beat Sprite Fusion strike() strobe curve (lines 67).
	if age < 0.0:
		return 0.0
	if age < 0.03:
		return 1.0
	if age < 0.06:
		return 0.55
	if age < 0.10:
		return 0.95
	if age < 0.14:
		return 0.40
	if age < 0.17:
		return 0.70
	return 0.0


func _update_visuals(_dt: float) -> void:
	var active_k := 0.0

	# Update each stroke's live strobe & Phase 4 dotted afterglow breakup.
	for s in _strokes:
		if not s.struck:
			s.mesh_instance.visible = false
			continue
		var age := _elapsed - s.trigger_time
		var env := _strobe_envelope(age)
		if env > 0.0:
			var k := env * s.strength
			active_k = maxf(active_k, k)
			s.mesh_instance.visible = true
			s.mat.set_shader_parameter(&"intensity", k)
			s.mat.set_shader_parameter(&"afterglow", 0.0)
			s.mat.set_shader_parameter(&"leader_mode", 0.0)
		elif age < 0.45:
			var after_t := clampf((age - 0.17) / 0.28, 0.0, 1.0)
			s.mesh_instance.visible = true
			s.mat.set_shader_parameter(&"afterglow", after_t)
			s.mat.set_shader_parameter(&"intensity", 0.8 * s.strength)
		else:
			s.mesh_instance.visible = false

	# Layered HDR impact orb follows the live bolt strobe.
	var show_core := active_k > 0.01
	_core_outer.visible = show_core
	_core_mid.visible = show_core
	_core_inner.visible = show_core
	if show_core:
		var sc := 0.50 + 0.55 * active_k
		_core_outer.scale = Vector3(sc * 1.25, sc * 0.72, sc * 1.25)
		_core_mid.scale = Vector3(sc * 1.15, sc * 0.78, sc * 1.15)
		_core_inner.scale = Vector3.ONE * sc

	# Expanding electric ground shockwave ring (0..0.38s).
	if _elapsed < 0.38:
		_ring_mesh.visible = true
		_ring_mat.set_shader_parameter(&"progress", clampf(_elapsed / 0.38, 0.0, 1.0))
	else:
		_ring_mesh.visible = false

	# Radial 7-bolt electric impact star refreshed at 30 Hz during 0..0.28s (impact()).
	if _elapsed < 0.28:
		var step_idx := int(floor(_elapsed * 30.0))
		if step_idx != _star_step:
			_star_step = step_idx
			_rebuild_impact_star()
		_star_mesh.visible = true
		_star_mat.set_shader_parameter(&"intensity", clampf(1.0 - _elapsed / 0.32, 0.0, 1.0) * intensity_scale)
	else:
		_star_mesh.visible = false

	# Skittering ground crawl arcs around impact crater (strike() lines 93-97).
	if _last_struck >= 0:
		var since_last := _elapsed - _strokes[_last_struck].trigger_time
		if since_last < 0.42 and _crawls.size() < 5 and randf() < 0.55 * clampf(1.0 - since_last / 0.42, 0.0, 1.0):
			_spawn_ground_crawl()

	for i in range(_crawls.size() - 1, -1, -1):
		var c := _crawls[i]
		var age := _elapsed - c.spawn_time
		if age >= c.lifetime:
			c.mesh_instance.queue_free()
			_crawls.remove_at(i)
		else:
			c.mat.set_shader_parameter(&"intensity", clampf(1.0 - age / c.lifetime, 0.0, 1.0) * intensity_scale)

	# Ground scorch mark cools from incandescent HEAT_RAMP to charred SOOT, then fades.
	var scorch_heat := pow(clampf(1.0 - _elapsed / 1.45, 0.0, 1.0), 1.3)
	var scorch_opacity := clampf(1.0 - maxf(_elapsed - 1.35, 0.0) / 0.95, 0.0, 1.0)
	_scorch_mesh.visible = scorch_opacity > 0.01
	_scorch_mat.set_shader_parameter(&"heat", scorch_heat)
	_scorch_mat.set_shader_parameter(&"opacity", scorch_opacity)

	# Dynamic OmniLight3D pulsing with bolt strobe + lingering afterglow.
	var glow_tail := 0.35 * clampf(1.0 - _elapsed / 0.9, 0.0, 1.0)
	var energy := (active_k * 6.5 + glow_tail * 2.2) * intensity_scale
	_light.light_energy = energy
	_light.visible = energy > 0.04


func _rebuild_impact_star() -> void:
	var t := _elapsed
	var len_k := _out_back(t / 0.07, 2.2) if t < 0.07 else maxf(0.18, 1.0 - (t - 0.07) / 0.25)
	var all_paths: Array[ElectricBoltMesh.BoltPath] = []
	var origin := Vector3(0.0, 0.22, 0.0)
	for i in 7:
		var a := (float(i) / 7.0) * TAU + randf_range(-0.18, 0.18)
		var elev := randf_range(0.08, 0.65)
		var radius := randf_range(0.85, 1.55) * len_k * (ring_radius / 2.6)
		var tip := origin + Vector3(cos(a) * cos(elev) * radius, sin(elev) * radius, sin(a) * cos(elev) * radius)
		all_paths.append_array(ElectricBoltMesh.generate_bolt(origin, tip, 0.28, 0.35, 0.9, 0, 1))
	_star_mesh.mesh = ElectricBoltMesh.build_mesh(all_paths, 0.068)


func _spawn_ground_crawl() -> void:
	var a := randf_range(0.0, TAU)
	var start_r := randf_range(0.18, 0.55)
	var end_r := start_r + randf_range(0.75, 1.85)
	var a2 := a + randf_range(-0.55, 0.55)
	var p0 := Vector3(cos(a) * start_r, 0.08, sin(a) * start_r)
	var p1 := Vector3(cos(a2) * end_r, randf_range(0.05, 0.22), sin(a2) * end_r)
	var paths := ElectricBoltMesh.generate_bolt(p0, p1, 0.34, 0.22, 0.72, 0, 1)

	var mi := MeshInstance3D.new()
	mi.mesh = ElectricBoltMesh.build_mesh(paths, 0.055)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ElectricBoltMesh.make_bolt_material()
	mi.material_override = mat
	add_child(mi)

	var c := CrawlArc.new()
	c.mesh_instance = mi
	c.mat = mat
	c.spawn_time = _elapsed
	c.lifetime = randf_range(0.06, 0.10)
	_crawls.append(c)


static func _out_back(t: float, s: float = 1.7) -> float:
	var u := clampf(t, 0.0, 1.0) - 1.0
	return 1.0 + (s + 1.0) * u * u * u + s * u * u
