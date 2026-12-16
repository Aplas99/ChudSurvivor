class_name BurnAura3D
extends Node3D

## Passive Ability 2: Crisp, Scalable LoL-Style Burn Aura (Image 3 reference).
## Uses the editable scene `res://vfx/fire/burn_aura_3d.tscn` (FloorRing,
## EdgeWall, and RimSparks GPUParticles3D) + `.tres` ShaderMaterials so you can
## tweak colors, rim shimmer, and particle curves directly in the Godot Editor.

const RING_MAT_RES: ShaderMaterial = preload("res://vfx/fire/mat_burn_aura_ring.tres")
const EDGE_MAT_RES: ShaderMaterial = preload("res://vfx/fire/mat_burn_aura_edge.tres")

const BASE_RADIUS := 3.35
const PULSE_INTERVAL := 0.65
const BASE_PULSE_DAMAGE := 6.0
const BASE_BURN_DPS := 6.5

var player: Player3D
var level: int = 1

var _pulse_timer: float = 0.0
var _elapsed: float = 0.0
var _last_radius: float = -1.0
var _ring_mesh: MeshInstance3D
var _ring_mat: ShaderMaterial
var _edge_wall: MeshInstance3D
var _edge_wall_mat: ShaderMaterial
var _edge_particles: GPUParticles3D
var _edge_proc: ParticleProcessMaterial


func _ready() -> void:
	_bind_or_build_visuals()


func configure(owner_player: Player3D, ability_level: int = 1) -> void:
	player = owner_player
	level = maxi(ability_level, 1)


func _physics_process(delta: float) -> void:
	var has_player := is_instance_valid(player)
	if has_player and player.health and player.health.is_dead():
		visible = false
		return
	visible = true

	var ts := player.time.scale if (has_player and player.time) else 1.0
	var dt := delta * ts
	_elapsed += dt
	_pulse_timer += dt

	var radius := _get_radius() if has_player else BASE_RADIUS
	var pulse_u := clampf(_pulse_timer / PULSE_INTERVAL, 0.0, 1.0)

	if _ring_mesh and _ring_mat:
		_ring_mesh.scale = Vector3(radius * 2.0, radius * 2.0, 1.0)
		_ring_mat.set_shader_parameter(&"aura_radius", radius)
		_ring_mat.set_shader_parameter(&"pulse_progress", pulse_u)

	if _edge_wall and _edge_wall_mat:
		_edge_wall.scale = Vector3(radius * 0.965, 1.0, radius * 0.965)
		_edge_wall.rotation.y = _elapsed * 0.08
		_edge_wall_mat.set_shader_parameter(&"pulse_boost", maxf(0.0, 1.0 - pulse_u * 2.5))

	if _edge_proc and not is_equal_approx(radius, _last_radius):
		_last_radius = radius
		_edge_proc.emission_ring_radius = radius * 0.965
		_edge_proc.emission_ring_inner_radius = radius * 0.92

	if _pulse_timer >= PULSE_INTERVAL:
		_pulse_timer -= PULSE_INTERVAL
		if has_player:
			_do_pulse(radius)


func _get_radius() -> float:
	var bonus_r := player.cards.passive_radius_flat if (player and player.cards) else 0.0
	return BASE_RADIUS + bonus_r + float(level - 1) * 0.35


func _get_pulse_damage() -> float:
	var pwr := player.cards.get_effective_passive_power() if (player and player.cards) else 1.0
	return (BASE_PULSE_DAMAGE + float(level - 1) * 2.5) * pwr


func _get_burn_dps() -> float:
	var pwr := player.cards.get_effective_passive_power() if (player and player.cards) else 1.0
	return (BASE_BURN_DPS + float(level - 1) * 2.0) * pwr


func _do_pulse(radius: float) -> void:
	var origin := player.global_position
	var max_sq := radius * radius
	var dmg := _get_pulse_damage()
	var dps := _get_burn_dps()
	var fx_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root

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
		if player and player.cards:
			var inf := player.cards.get_ability_infusions(&"burn_aura")
			if not inf.is_empty():
				InfusionRegistry.apply_infusion_on_hit(player, enemy, hc.last_damage_taken, inf, ctx)
		if fx_parent:
			DamageNumber3D.spawn(fx_parent, enemy.global_position + Vector3(0.0, 1.25, 0.0), hc.last_damage_taken, 0.85)
	if hit_any:
		AudioManager.play_sfx(self, &"burn_pulse")


func _bind_or_build_visuals() -> void:
	# Bind to nodes authored in burn_aura_3d.tscn if present; otherwise build fallback.
	_ring_mesh = get_node_or_null(^"FloorRing") as MeshInstance3D
	if _ring_mesh == null:
		_ring_mesh = MeshInstance3D.new()
		_ring_mesh.name = &"FloorRing"
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		_ring_mesh.mesh = quad
		_ring_mesh.rotation.x = -PI * 0.5
		_ring_mesh.position = Vector3(0.0, 0.055, 0.0)
		_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ring_mesh)
	var src_ring := _ring_mesh.material_override as ShaderMaterial
	_ring_mat = (src_ring if src_ring else RING_MAT_RES).duplicate() as ShaderMaterial
	_ring_mesh.material_override = _ring_mat

	_edge_wall = get_node_or_null(^"EdgeWall") as MeshInstance3D
	if _edge_wall == null:
		_edge_wall = MeshInstance3D.new()
		_edge_wall.name = &"EdgeWall"
		var cyl := CylinderMesh.new()
		cyl.top_radius = 1.0
		cyl.bottom_radius = 1.0
		cyl.height = 0.52
		cyl.radial_segments = 48
		cyl.rings = 1
		cyl.cap_top = false
		cyl.cap_bottom = false
		_edge_wall.mesh = cyl
		_edge_wall.position = Vector3(0.0, 0.31, 0.0)
		_edge_wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_edge_wall)
	var src_edge := _edge_wall.material_override as ShaderMaterial
	_edge_wall_mat = (src_edge if src_edge else EDGE_MAT_RES).duplicate() as ShaderMaterial
	_edge_wall.material_override = _edge_wall_mat

	_edge_particles = get_node_or_null(^"RimSparks") as GPUParticles3D
	if _edge_particles != null and _edge_particles.process_material is ParticleProcessMaterial:
		_edge_proc = (_edge_particles.process_material as ParticleProcessMaterial).duplicate() as ParticleProcessMaterial
		_edge_particles.process_material = _edge_proc
