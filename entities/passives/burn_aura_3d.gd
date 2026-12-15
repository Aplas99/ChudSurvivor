class_name BurnAura3D
extends Node3D

## Passive Ability 2: Pulsing Burn Aura.
## Radiates a fiery animated ground ring around the player without interrupting
## manual combat states. Periodically damages enemies inside and applies
## deterministic Burn stacks so Combo 3 Electric Finisher or Thunder Step can
## detonate PLASMA.
## Scales with `passive_power_multiplier`, `passive_radius_flat`, and `dot_spread_*`.

const RING_SHADER: Shader = preload("res://vfx/fire/burn_aura_ring.gdshader")
const FLAME_SHADER: Shader = preload("res://vfx/fire/fire_flame.gdshader")

const BASE_RADIUS := 3.35
const PULSE_INTERVAL := 0.65
const BASE_PULSE_DAMAGE := 6.0
const BASE_BURN_DPS := 6.5
const PERIMETER_FLAMES := 8

var player: Player3D
var level: int = 1

var _pulse_timer: float = 0.0
var _elapsed: float = 0.0
var _ring_mesh: MeshInstance3D
var _ring_mat: ShaderMaterial
var _flames: Array[MeshInstance3D] = []
var _embers: Array[Dictionary] = []
var _ember_mesh: BoxMesh
var _light: OmniLight3D


func _ready() -> void:
	_build_visuals()


func configure(owner_player: Player3D, ability_level: int = 1) -> void:
	player = owner_player
	level = maxi(ability_level, 1)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(player) or (player.health and player.health.is_dead()):
		visible = false
		return
	visible = true

	var ts := player.time.scale if player.time else 1.0
	var dt := delta * ts
	_elapsed += dt
	_pulse_timer += dt

	var radius := _get_radius()
	var pulse_u := clampf(_pulse_timer / PULSE_INTERVAL, 0.0, 1.0)

	if _ring_mesh:
		_ring_mesh.scale = Vector3(radius * 2.0, radius * 2.0, 1.0)
		_ring_mat.set_shader_parameter(&"pulse_progress", pulse_u)

	# Orbiting perimeter flame licks slowly circling the edge of the burn ring.
	var flame_r := radius * 0.87
	for i in _flames.size():
		var a := (float(i) / float(PERIMETER_FLAMES)) * TAU + _elapsed * 0.55
		var flare := 1.0 + 0.25 * (1.0 - pulse_u) + 0.14 * sin(_elapsed * 7.5 + float(i) * 1.9)
		_flames[i].position = Vector3(cos(a) * flame_r, 0.30 * flare, sin(a) * flame_r)
		_flames[i].scale = Vector3(0.42 * flare, 0.58 * flare, 0.42)

	if _light:
		_light.light_energy = 1.15 + 0.85 * (1.0 - pulse_u)

	_tick_embers(dt, radius)

	if _pulse_timer >= PULSE_INTERVAL:
		_pulse_timer -= PULSE_INTERVAL
		_do_pulse(radius)


func _get_radius() -> float:
	var bonus_r := player.cards.passive_radius_flat if (player and player.cards) else 0.0
	return BASE_RADIUS + bonus_r + float(level - 1) * 0.35


func _get_pulse_damage() -> float:
	var pwr := player.cards.passive_power_multiplier if (player and player.cards) else 1.0
	return (BASE_PULSE_DAMAGE + float(level - 1) * 2.5) * pwr


func _get_burn_dps() -> float:
	var pwr := player.cards.passive_power_multiplier if (player and player.cards) else 1.0
	return (BASE_BURN_DPS + float(level - 1) * 2.0) * pwr


func _do_pulse(radius: float) -> void:
	var origin := player.global_position
	var max_sq := radius * radius
	var dmg := _get_pulse_damage()
	var dps := _get_burn_dps()
	var fx_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root

	# Burst a few glowing ember sparks off the ring edge on every pulse.
	for i in 5:
		_spawn_ember(radius * randf_range(0.55, 0.95))

	var hit_any := false
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if not (node is Node3D):
			continue
		var enemy := node as Node3D
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc == null or hc.is_dead():
			continue
		var flat := Vector2(enemy.global_position.x - origin.x, enemy.global_position.z - origin.z)
		if flat.length_squared() > max_sq:
			continue

		hit_any = true
		var ctx := HitContext.create(player, &"burn_aura", &"aura", &"fire", 0)
		ctx.status_element = &"fire"
		ctx.status_amount = 1.0

		hc.take_damage(dmg, null)
		var status := StatusEffectComponent.ensure(enemy)
		status.apply_burn(1, dps, StatusEffectComponent.BURN_BASE_DURATION, player)
		if fx_parent:
			DamageNumber3D.spawn(fx_parent, enemy.global_position + Vector3(0.0, 1.25, 0.0), hc.last_damage_taken, 0.85)
	if hit_any:
		AudioManager.play_sfx(self, &"burn_pulse")


func _spawn_ember(at_radius: float) -> void:
	if _embers.size() >= 14:
		return
	var a := randf_range(0.0, TAU)
	var mi := MeshInstance3D.new()
	mi.mesh = _ember_mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(3.0, 1.45, 0.3, 1.0)
	mi.material_override = mat
	mi.position = Vector3(cos(a) * at_radius, 0.14, sin(a) * at_radius)
	add_child(mi)
	_embers.append({
		"node": mi,
		"mat": mat,
		"vel": Vector3(randf_range(-0.4, 0.4), randf_range(1.1, 2.2), randf_range(-0.4, 0.4)),
		"life": randf_range(0.45, 0.85),
		"max": 0.85,
		"seed": randf() * 10.0,
	})


func _tick_embers(dt: float, radius: float) -> void:
	if randf() < dt * 8.0:
		_spawn_ember(radius * randf_range(0.7, 0.92))
	for i in range(_embers.size() - 1, -1, -1):
		var e: Dictionary = _embers[i]
		var life := float(e["life"]) - dt
		var mi := e["node"] as MeshInstance3D
		if life <= 0.0 or not is_instance_valid(mi):
			if is_instance_valid(mi):
				mi.queue_free()
			_embers.remove_at(i)
			continue
		e["life"] = life
		var vel := e["vel"] as Vector3
		var s := float(e["seed"])
		mi.position += (vel + Vector3(sin(_elapsed * 5.0 + s) * 0.4, 0.0, cos(_elapsed * 4.5 + s) * 0.4)) * dt
		var k := clampf(life / float(e["max"]), 0.0, 1.0)
		var mat := e["mat"] as StandardMaterial3D
		mat.albedo_color = Color(lerpf(2.4, 3.4, k), lerpf(0.45, 1.95, k), 0.2, k)
		mi.scale = Vector3.ONE * (0.5 + 0.7 * k)


func _build_visuals() -> void:
	# Ground fire ring quad (oriented flat on XZ).
	_ring_mesh = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_ring_mesh.mesh = quad
	_ring_mesh.rotation.x = -PI * 0.5
	_ring_mesh.position = Vector3(0.0, 0.06, 0.0)
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = RING_SHADER
	_ring_mesh.material_override = _ring_mat
	add_child(_ring_mesh)

	# Stylized perimeter flame tongues.
	var flame_quad := QuadMesh.new()
	flame_quad.size = Vector2.ONE
	for i in PERIMETER_FLAMES:
		var fm := MeshInstance3D.new()
		fm.mesh = flame_quad
		fm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var fmat := ShaderMaterial.new()
		fmat.shader = FLAME_SHADER
		fmat.set_shader_parameter(&"seed", float(i) * 1.37)
		fmat.set_shader_parameter(&"speed", randf_range(5.5, 7.2))
		fm.material_override = fmat
		add_child(fm)
		_flames.append(fm)

	_ember_mesh = BoxMesh.new()
	_ember_mesh.size = Vector3(0.055, 0.09, 0.055)

	_light = OmniLight3D.new()
	_light.position = Vector3(0.0, 0.85, 0.0)
	_light.light_color = Color(1.0, 0.52, 0.16)
	_light.light_energy = 1.4
	_light.light_specular = 0.12
	_light.omni_range = 5.2
	_light.omni_attenuation = 1.5
	_light.shadow_enabled = false
	add_child(_light)
