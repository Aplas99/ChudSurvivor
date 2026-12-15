class_name BurnAura3D
extends Node3D

## Passive Ability 2: Pulsing Burn Aura.
## Radiates a fiery ground ring around the player without interrupting manual
## combat states. Periodically damages enemies inside and applies deterministic
## Burn stacks so Combo 3 Electric Finisher or Thunder Step can detonate PLASMA.
## Scales with `passive_power_multiplier`, `passive_radius_flat`, and `dot_spread_*`.

const BASE_RADIUS := 3.35
const PULSE_INTERVAL := 0.65
const BASE_PULSE_DAMAGE := 6.0
const BASE_BURN_DPS := 6.5

var player: Player3D
var level: int = 1

var _pulse_timer: float = 0.0
var _elapsed: float = 0.0
var _ring_mesh: MeshInstance3D
var _ring_mat: StandardMaterial3D


func _ready() -> void:
	_build_ring()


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
	if _ring_mesh:
		var pulse_wave := 1.0 + 0.04 * sin(_elapsed * 6.0)
		_ring_mesh.scale = Vector3(radius * pulse_wave, 1.0, radius * pulse_wave)
		_ring_mat.albedo_color.a = 0.34 + 0.14 * sin(_elapsed * 6.0)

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

		var ctx := HitContext.create(player, &"burn_aura", &"aura", &"fire", 0)
		ctx.status_element = &"fire"
		ctx.status_amount = 1.0

		hc.take_damage(dmg, null)
		var status := StatusEffectComponent.ensure(enemy)
		status.apply_burn(1, dps, StatusEffectComponent.BURN_BASE_DURATION, player)
		if fx_parent:
			DamageNumber3D.spawn(fx_parent, enemy.global_position + Vector3(0.0, 1.25, 0.0), hc.last_damage_taken, 0.85)


func _build_ring() -> void:
	_ring_mesh = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.94
	torus.outer_radius = 1.0
	torus.rings = 40
	torus.ring_segments = 8
	_ring_mesh.mesh = torus
	_ring_mesh.position = Vector3(0.0, 0.12, 0.0)
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.albedo_color = Color(2.8, 0.85, 0.2, 0.42)
	_ring_mesh.material_override = _ring_mat
	add_child(_ring_mesh)
