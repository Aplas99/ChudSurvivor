class_name FrostOrbit3D
extends Node3D

## Passive Ability 1: Orbiting Frost Crystals.
## Circles the player autonomously without interrupting manual ATTACK/BLOCK/DODGE
## states or triggering player hit-stop. Deals Frost damage and builds deterministic
## Chill -> Freeze so Combo 3 finishers can detonate SHATTER.
## Scales with `bonus_projectiles` (extra orbiting crystals), `passive_power_multiplier`,
## and `passive_radius_flat`.

const ICE_SHADER: Shader = preload("res://vfx/ice/ice_crystal.gdshader")
const TRAIL_SHADER: Shader = preload("res://vfx/pickup/pickup_trail.gdshader")
const STAR_SHADER: Shader = preload("res://vfx/pickup/pickup_star.gdshader")

const BASE_ORBS := 2
const BASE_RADIUS := 2.35
const BASE_ANGULAR_SPEED := 2.85
const BASE_DAMAGE := 9.0
const CHILL_PER_HIT := 40.0
const HIT_RADIUS := 0.78
const PER_TARGET_COOLDOWN := 0.45
const TRAIL_SAMPLES := 9

var player: Player3D
var level: int = 1

var _angle: float = 0.0
var _orbs: Array[MeshInstance3D] = []
var _trails: Array[MeshInstance3D] = []
var _trail_histories: Array[Array] = []
var _sparkles: Array[MeshInstance3D] = []
var _orb_mesh: ArrayMesh
var _orb_mat: ShaderMaterial
var _trail_mat: ShaderMaterial
var _sparkle_mesh: QuadMesh
var _sparkle_mat: ShaderMaterial
var _target_cooldowns: Dictionary[int, float] = {}
var _elapsed: float = 0.0


func _ready() -> void:
	_build_shared_assets()
	_sync_orb_count()


func configure(owner_player: Player3D, ability_level: int = 1) -> void:
	player = owner_player
	level = maxi(ability_level, 1)
	if is_inside_tree():
		_sync_orb_count()


func _physics_process(delta: float) -> void:
	if not is_instance_valid(player) or (player.health and player.health.is_dead()):
		visible = false
		return
	visible = true

	var ts := player.time.scale if player.time else 1.0
	var dt := delta * ts
	_elapsed += dt
	_angle = fmod(_angle + BASE_ANGULAR_SPEED * dt, TAU)

	_sync_orb_count()
	var radius := _get_radius()
	var count := _orbs.size()

	for i in count:
		var a := _angle + (float(i) / float(maxi(count, 1))) * TAU
		var bob := sin(_elapsed * 3.8 + float(i) * 1.7) * 0.14
		var local_pos := Vector3(cos(a) * radius, 1.0 + bob, sin(a) * radius)
		_orbs[i].position = local_pos
		# Lean the crystal forward along its orbit tangent while spinning around its spine.
		_orbs[i].rotation = Vector3(0.28, -a + _elapsed * 3.2, 0.22 * sin(_elapsed * 4.5 + float(i)))

		# Orbiting frost glint star pulsing beside the crystal tip.
		if i < _sparkles.size():
			var gl := fposmod(_elapsed * 1.1 + float(i) * 0.43, 1.0)
			var sc := 0.24 * sin(gl * PI) if gl < 0.45 else 0.0
			_sparkles[i].visible = sc > 0.02
			_sparkles[i].position = local_pos + Vector3(0.0, 0.28, 0.0)
			_sparkles[i].scale = Vector3.ONE * sc

		# Update curved frosty ribbon trail in local space.
		var hist: Array = _trail_histories[i]
		hist.push_front(local_pos)
		if hist.size() > TRAIL_SAMPLES:
			hist.pop_back()
		_rebuild_trail_mesh(_trails[i], hist)

		_check_orb_hits(_orbs[i].global_position)


func _get_orb_count() -> int:
	var bonus := player.cards.bonus_projectiles if (player and player.cards) else 0
	return maxi(BASE_ORBS + (level - 1) + bonus, 1)


func _get_radius() -> float:
	var bonus_r := player.cards.passive_radius_flat if (player and player.cards) else 0.0
	return BASE_RADIUS + bonus_r + float(level - 1) * 0.18


func _get_damage() -> float:
	var pwr := player.cards.get_effective_passive_power() if (player and player.cards) else 1.0
	return (BASE_DAMAGE + float(level - 1) * 3.5) * pwr


func _check_orb_hits(orb_pos: Vector3) -> void:
	var hit_sq := HIT_RADIUS * HIT_RADIUS
	var fx_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root

	for node in get_tree().get_nodes_in_group(&"enemies"):
		if not (node is Node3D):
			continue
		var enemy := node as Node3D
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc == null or hc.is_dead():
			continue
		var eid := enemy.get_instance_id()
		if _elapsed < float(_target_cooldowns.get(eid, 0.0)):
			continue
		var enemy_center := enemy.global_position + Vector3(0.0, 0.95, 0.0)
		if orb_pos.distance_squared_to(enemy_center) > hit_sq:
			continue

		_target_cooldowns[eid] = _elapsed + PER_TARGET_COOLDOWN
		var dmg := _get_damage()
		var ctx := HitContext.create(player, &"frost_orbit", &"orbit", &"frost", 0)
		ctx.status_element = &"frost"
		ctx.status_amount = CHILL_PER_HIT + float(level - 1) * 10.0

		hc.take_damage(dmg, null)
		AudioManager.play_sfx_at(self, &"frost_hit", enemy_center)
		if fx_parent:
			var dir := (enemy_center - orb_pos).normalized()
			HitSpark3D.spawn(fx_parent, enemy_center, dir, 0.85, Color(0.65, 2.35, 3.6, 1.0))
			DamageNumber3D.spawn(fx_parent, enemy_center + Vector3(0.0, 0.35, 0.0), hc.last_damage_taken, 0.9)
		ReactionResolver.resolve_hit(player, enemy, hc.last_damage_taken, ctx)
		if player and player.cards:
			var inf := player.cards.get_ability_infusions(&"frost_orbit")
			if not inf.is_empty():
				InfusionRegistry.apply_infusion_on_hit(player, enemy, hc.last_damage_taken, inf, ctx)


func _sync_orb_count() -> void:
	var desired := _get_orb_count()
	while _orbs.size() < desired:
		var mi := MeshInstance3D.new()
		mi.mesh = _orb_mesh
		mi.material_override = _orb_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_orbs.append(mi)

		var tm := MeshInstance3D.new()
		tm.material_override = _trail_mat
		tm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(tm)
		_trails.append(tm)
		_trail_histories.append([])

		var sp := MeshInstance3D.new()
		sp.mesh = _sparkle_mesh
		sp.material_override = _sparkle_mat
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(sp)
		_sparkles.append(sp)

	while _orbs.size() > desired:
		var extra: MeshInstance3D = _orbs.pop_back()
		if is_instance_valid(extra):
			extra.queue_free()
		var extra_t: MeshInstance3D = _trails.pop_back()
		if is_instance_valid(extra_t):
			extra_t.queue_free()
		_trail_histories.pop_back()
		var extra_s: MeshInstance3D = _sparkles.pop_back()
		if is_instance_valid(extra_s):
			extra_s.queue_free()


func _rebuild_trail_mesh(target: MeshInstance3D, pts: Array) -> void:
	var count := pts.size()
	if count < 2:
		target.visible = false
		return
	target.visible = true

	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var half_w := 0.11

	for i in count:
		var u := float(i) / float(count - 1)
		var p: Vector3 = pts[i]
		var w := half_w * lerpf(1.0, 0.15, u)
		verts.append(p + Vector3(0.0, w, 0.0))
		verts.append(p - Vector3(0.0, w, 0.0))
		uvs.append(Vector2(u, 0.0))
		uvs.append(Vector2(u, 1.0))

	for i in range(count - 1):
		var v := i * 2
		indices.append_array([v, v + 1, v + 2, v + 1, v + 3, v + 2])

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	target.mesh = mesh


func _build_shared_assets() -> void:
	# Crisp flat-shaded 6-sided faceted ice shard crystal (clockwise outward faces).
	var sides := 6
	var top := Vector3(0.0, 0.36, 0.0)
	var bot := Vector3(0.0, -0.34, 0.0)
	var girdle_y := 0.05
	var girdle_r := 0.17

	var ring: Array[Vector3] = []
	for i in sides:
		var a := (float(i) / float(sides)) * TAU
		ring.append(Vector3(cos(a) * girdle_r, girdle_y, sin(a) * girdle_r))

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for i in sides:
		var a := ring[i]
		var b := ring[(i + 1) % sides]
		var n_up := (b - top).cross(a - top).normalized()
		verts.append_array([top, a, b])
		norms.append_array([n_up, n_up, n_up])
		var n_dn := (a - bot).cross(b - bot).normalized()
		verts.append_array([bot, b, a])
		norms.append_array([n_dn, n_dn, n_dn])

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	_orb_mesh = ArrayMesh.new()
	_orb_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)

	_orb_mat = ShaderMaterial.new()
	_orb_mat.shader = ICE_SHADER

	_trail_mat = ShaderMaterial.new()
	_trail_mat.shader = TRAIL_SHADER
	_trail_mat.set_shader_parameter(&"head_color", Color(0.863, 0.984, 1.0))
	_trail_mat.set_shader_parameter(&"mid_color", Color(0.384, 0.784, 0.957))
	_trail_mat.set_shader_parameter(&"tail_color", Color(0.173, 0.345, 0.667))
	_trail_mat.set_shader_parameter(&"hdr_boost", 2.0)
	_trail_mat.set_shader_parameter(&"opacity", 0.78)

	_sparkle_mesh = QuadMesh.new()
	_sparkle_mesh.size = Vector2.ONE
	_sparkle_mat = ShaderMaterial.new()
	_sparkle_mat.shader = STAR_SHADER
	_sparkle_mat.set_shader_parameter(&"star_color", Color(0.651, 0.925, 1.0))
	_sparkle_mat.set_shader_parameter(&"core_color", Color(1.0, 1.0, 1.0))
	_sparkle_mat.set_shader_parameter(&"hdr_boost", 2.6)
