class_name BurnAura3D
extends Node3D

## Passive Ability 2: Crisp, Scalable LoL-Style Burn Aura (Image 3 reference).
## - Razor-sharp double outer boundary ring + compass tick marks that stay
##   crisp at any radius scale (scales cleanly with `passive_radius_flat`).
## - Ultra-clear low-opacity center around the player so combat stays readable.
## - Subtle vertical perimeter shimmer wall + sparse GPUParticles3D edge motes
##   strictly on the outer ring (no flames/particles cluttering the middle).

const RING_SHADER: Shader = preload("res://vfx/fire/burn_aura_ring.gdshader")
const EDGE_WALL_SHADER: Shader = preload("res://vfx/fire/aura_edge_wall.gdshader")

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
		_ring_mat.set_shader_parameter(&"aura_radius", radius)
		_ring_mat.set_shader_parameter(&"pulse_progress", pulse_u)

	if _edge_wall:
		_edge_wall.scale = Vector3(radius * 0.965, 1.0, radius * 0.965)
		_edge_wall.rotation.y = _elapsed * 0.08
		_edge_wall_mat.set_shader_parameter(&"pulse_boost", maxf(0.0, 1.0 - pulse_u * 2.5))

	if _edge_proc and not is_equal_approx(radius, _last_radius):
		_last_radius = radius
		_edge_proc.emission_ring_radius = radius * 0.965
		_edge_proc.emission_ring_inner_radius = radius * 0.92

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


func _build_visuals() -> void:
	# 1. Crisp geometric ground aura quad (scalable in world space).
	_ring_mesh = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_ring_mesh.mesh = quad
	_ring_mesh.rotation.x = -PI * 0.5
	_ring_mesh.position = Vector3(0.0, 0.055, 0.0)
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = RING_SHADER
	_ring_mesh.material_override = _ring_mat
	add_child(_ring_mesh)

	# 2. Delicate vertical light-ray perimeter cylinder strictly along the outer edge.
	_edge_wall = MeshInstance3D.new()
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
	_edge_wall_mat = ShaderMaterial.new()
	_edge_wall_mat.shader = EDGE_WALL_SHADER
	_edge_wall.material_override = _edge_wall_mat
	add_child(_edge_wall)

	# 3. Very sparse, restrained GPUParticles3D rim specks ONLY on the outer border.
	_edge_particles = GPUParticles3D.new()
	_edge_particles.amount = 10
	_edge_particles.lifetime = 0.95
	_edge_particles.position = Vector3(0.0, 0.10, 0.0)
	_edge_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_edge_proc = ParticleProcessMaterial.new()
	_edge_proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	_edge_proc.emission_ring_axis = Vector3.UP
	_edge_proc.emission_ring_height = 0.08
	_edge_proc.emission_ring_radius = BASE_RADIUS * 0.965
	_edge_proc.emission_ring_inner_radius = BASE_RADIUS * 0.92
	_edge_proc.direction = Vector3.UP
	_edge_proc.spread = 12.0
	_edge_proc.initial_velocity_min = 0.45
	_edge_proc.initial_velocity_max = 0.95
	_edge_proc.gravity = Vector3.ZERO
	_edge_proc.scale_min = 0.65
	_edge_proc.scale_max = 1.15

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 0.92, 0.65, 0.95),
		Color(1.0, 0.56, 0.16, 0.72),
		Color(0.85, 0.22, 0.06, 0.0),
	])
	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = grad
	_edge_proc.color_ramp = grad_tex
	_edge_particles.process_material = _edge_proc

	var speck_mesh := QuadMesh.new()
	speck_mesh.size = Vector2(0.09, 0.09)
	var speck_mat := StandardMaterial3D.new()
	speck_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	speck_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	speck_mat.vertex_color_use_as_albedo = true
	speck_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	speck_mat.billboard_keep_scale = true
	speck_mesh.material = speck_mat
	_edge_particles.draw_pass_1 = speck_mesh
	add_child(_edge_particles)
