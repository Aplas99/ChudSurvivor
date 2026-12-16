class_name XpPickup3D
extends Node3D

## Native 3D XP pickup & collection VFX built from Sprite Fusion's `pickup.ts`:
## - Drop hop arc with floor bounce when spawned from a defeated enemy.
## - Idle sinusoidal hover, faceted cel-shaded crystal spin, dynamic contact
##   shadow, 2 orbiting cross-star motes, and periodic upper-left facet glint.
## - Magnet proximity trigger: 0.10s anticipation squash/stretch LIFT -> 0.34s
##   high-arc 3D quadratic Bezier flight with glowing ribbon trail into player.
## - Arrival POP: grants XP, micro camera shake, squash-stretch white flash,
##   expanding shockwave ring, and radial 4-point star sparks that boomerang
##   back into the player to trigger mini absorption rings & rising motes.

signal collected(xp_amount: float)

enum PickupStyle {
	GOLD_GEM,
	CYAN_GEM,
	EMERALD_ORB,
	GOLD_COIN,
}

enum State {
	DROP_HOP,
	IDLE,
	LIFT,
	FLY,
	POPPED,
}

const CRYSTAL_SHADER: Shader = preload("res://vfx/pickup/pickup_crystal.gdshader")
const RING_SHADER: Shader = preload("res://vfx/pickup/pickup_ring.gdshader")
const STAR_SHADER: Shader = preload("res://vfx/pickup/pickup_star.gdshader")
const TRAIL_SHADER: Shader = preload("res://vfx/pickup/pickup_trail.gdshader")

const LIFT_DURATION := 0.10
const FLY_DURATION := 0.34
const MAX_TRAIL_POINTS := 7
const DROP_GRAVITY := 15.0

# Exact 6-stop Sprite Fusion `PALETTES` (WH, HI, LI, MI, DK, OUTLINE).
const PALETTE_GOLD: Array[Color] = [
	Color(1.0, 0.984, 0.91),   # #fffbe8
	Color(1.0, 0.925, 0.573),  # #ffec92
	Color(1.0, 0.824, 0.263),  # #ffd243
	Color(0.957, 0.663, 0.137),# #f4a923
	Color(0.659, 0.376, 0.102),# #a8601a
	Color(0.227, 0.114, 0.047),# #3a1d0c
]
const PALETTE_CYAN: Array[Color] = [
	Color(1.0, 1.0, 1.0),      # #ffffff
	Color(0.878, 0.980, 1.0),  # #e0faff
	Color(0.498, 0.878, 1.0),  # #7fe0ff
	Color(0.184, 0.620, 0.910),# #2f9ee8
	Color(0.114, 0.290, 0.659),# #1d4aa8
	Color(0.063, 0.102, 0.243),# #101a3e
]
const PALETTE_EMERALD: Array[Color] = [
	Color(1.0, 1.0, 1.0),      # #ffffff
	Color(0.902, 1.0, 0.878),  # #e6ffe0
	Color(0.549, 1.0, 0.478),  # #8cff7a
	Color(0.184, 0.788, 0.353),# #2fc95a
	Color(0.082, 0.478, 0.275),# #157a46
	Color(0.043, 0.180, 0.122),# #0b2e1f
]

static var _gem_mesh_cache: ArrayMesh
static var _orb_mesh_cache: SphereMesh
static var _coin_mesh_cache: CylinderMesh
static var _quad_mesh_cache: QuadMesh
static var _shadow_mesh_cache: CylinderMesh
static var _pop_orb_mesh_cache: SphereMesh


class HomingSpark extends RefCounted:
	var node: MeshInstance3D
	var mat: ShaderMaterial
	var trail_dots: Array[MeshInstance3D] = []
	var trail_mats: Array[ShaderMaterial] = []
	var trail_pos: Array[Vector3] = []
	var pos: Vector3
	var vel: Vector3
	var life: float
	var max_life: float
	var size: float


class RisingMote extends RefCounted:
	var node: MeshInstance3D
	var mat: ShaderMaterial
	var pos: Vector3
	var vel: Vector3
	var life: float
	var max_life: float
	var size: float


class RingWave extends RefCounted:
	var node: MeshInstance3D
	var mat: ShaderMaterial
	var spawn_time: float
	var duration: float


@export var xp_amount: float = 12.0
@export var style: PickupStyle = PickupStyle.GOLD_GEM
@export var magnet_radius: float = 5.0
@export var hover_height: float = 0.46
@export var min_idle_before_magnet: float = 0.22
@export var spark_count: int = 10
@export var visual_scale: float = 1.0

var ground_y: float = 0.0
var _spawn_pos: Vector3 = Vector3.ZERO
var _drop_vel: Vector3 = Vector3.ZERO
var _has_drop_hop: bool = false
var _bounced: bool = false

var _state: State = State.IDLE
var _elapsed: float = 0.0
var _idle_elapsed: float = 0.0
var _phase_offset: float = 0.0
var _collect_start_time: float = -1.0
var _pop_time: float = -1.0
var _collect_origin: Vector3 = Vector3.ZERO
var _item_world_pos: Vector3 = Vector3.ZERO
var _xp_awarded: bool = false
var _absorbed_sparks: int = 0
var _palette: Array[Color] = PALETTE_GOLD

var _item_pivot: Node3D
var _item_mesh: MeshInstance3D
var _item_mat: ShaderMaterial
var _shadow_mesh: MeshInstance3D
var _shadow_mat: StandardMaterial3D
var _glint_mesh: MeshInstance3D
var _glint_mat: ShaderMaterial
var _orbit_meshes: Array[MeshInstance3D] = []
var _pop_core_mesh: MeshInstance3D
var _pop_core_mat: StandardMaterial3D
var _trail_mesh: MeshInstance3D
var _trail_mat: ShaderMaterial
var _trail_points: Array[Vector3] = []
var _light: OmniLight3D

var _rings: Array[RingWave] = []
var _sparks: Array[HomingSpark] = []
var _motes: Array[RisingMote] = []


## Spawns a burst of 1..4 XP pickup crystals popping out of a defeated enemy.
static func spawn_drop_burst(
		parent: Node,
		origin: Vector3,
		total_xp: float,
		floor_y: float,
		pickup_style: PickupStyle = PickupStyle.GOLD_GEM
) -> Array[XpPickup3D]:
	var spawned: Array[XpPickup3D] = []
	if parent == null or total_xp <= 0.0:
		return spawned

	var gem_count := 1
	if total_xp >= 60.0:
		gem_count = 4
	elif total_xp >= 24.0:
		gem_count = 3
	elif total_xp >= 12.0:
		gem_count = 2

	var remaining := total_xp
	var base_angle := randf_range(0.0, TAU)
	for i in gem_count:
		var share := remaining if i == gem_count - 1 else roundf(total_xp / float(gem_count))
		remaining = maxf(remaining - share, 0.0)
		var angle := base_angle + (float(i) / float(gem_count)) * TAU + randf_range(-0.35, 0.35)
		var horiz_speed := randf_range(1.6, 2.8) if gem_count > 1 else randf_range(0.8, 1.5)
		var vel := Vector3(cos(angle) * horiz_speed, randf_range(3.8, 5.2), sin(angle) * horiz_speed)
		var fx := spawn(
			parent,
			origin + Vector3(0.0, 0.65, 0.0),
			share,
			floor_y,
			pickup_style,
			vel,
			0.18 + float(i) * 0.07
		)
		spawned.append(fx)
	return spawned


static func spawn(
		parent: Node,
		world_pos: Vector3,
		xp_value: float = 12.0,
		floor_y: float = 0.0,
		pickup_style: PickupStyle = PickupStyle.GOLD_GEM,
		initial_hop_vel: Vector3 = Vector3.ZERO,
		idle_delay: float = 0.22
) -> XpPickup3D:
	var fx := XpPickup3D.new()
	fx.xp_amount = xp_value
	fx.ground_y = floor_y
	fx.style = pickup_style
	fx.min_idle_before_magnet = idle_delay
	fx._spawn_pos = world_pos
	fx._drop_vel = initial_hop_vel
	fx._has_drop_hop = initial_hop_vel.length_squared() > 0.01
	parent.add_child(fx)
	fx.global_position = world_pos
	return fx


func _ready() -> void:
	add_to_group(&"xp_pickups")
	global_position = _spawn_pos
	_item_world_pos = _spawn_pos
	_phase_offset = randf_range(0.0, TAU)
	_palette = _get_palette(style)

	_ensure_shared_meshes()
	_build_visuals()

	if _has_drop_hop:
		_state = State.DROP_HOP
	else:
		_state = State.IDLE
		_item_world_pos.y = ground_y + hover_height
		_item_pivot.global_position = _item_world_pos


## Begins magnet lift + flight toward the active player (idempotent).
func collect() -> void:
	if _state == State.LIFT or _state == State.FLY or _state == State.POPPED:
		return
	_state = State.LIFT
	_collect_start_time = _elapsed
	_collect_origin = _item_world_pos
	_shadow_mesh.visible = false
	var target_player := _find_player()
	if target_player == null:
		_pop(null)


func get_state() -> State:
	return _state


func is_collected() -> bool:
	return _xp_awarded


func _process(delta: float) -> void:
	_elapsed += delta
	var player := _find_player()
	var target_pos := _get_target_chest(player)

	match _state:
		State.DROP_HOP:
			_tick_drop_hop(delta)
		State.IDLE:
			_tick_idle(delta, player)
		State.LIFT:
			_tick_lift(player, target_pos)
		State.FLY:
			_tick_fly(player, target_pos)
		State.POPPED:
			_tick_popped()

	_update_orbit_and_glint()
	_update_trail_ribbon()
	_update_rings()
	_update_sparks(delta, target_pos)
	_update_motes(delta)

	if _state == State.POPPED:
		var since_pop := _elapsed - _pop_time
		if since_pop > 0.55 and _rings.is_empty() and _sparks.is_empty() and _motes.is_empty():
			queue_free()


func _tick_drop_hop(delta: float) -> void:
	_drop_vel.y -= DROP_GRAVITY * delta
	_item_world_pos += _drop_vel * delta
	var floor_target := ground_y + hover_height * 0.72
	if _drop_vel.y < 0.0 and _item_world_pos.y <= floor_target:
		_item_world_pos.y = floor_target
		if not _bounced and absf(_drop_vel.y) > 1.8:
			_bounced = true
			_drop_vel.y = -_drop_vel.y * 0.36
			_drop_vel.x *= 0.55
			_drop_vel.z *= 0.55
		else:
			_state = State.IDLE
			_idle_elapsed = 0.0
			_drop_vel = Vector3.ZERO
	_item_pivot.global_position = _item_world_pos
	_item_pivot.rotation.y += delta * 3.8
	_update_shadow()
	_light.global_position = _item_world_pos


func _tick_idle(delta: float, player: Player3D) -> void:
	_idle_elapsed += delta
	var bob := sin(_elapsed * 3.4 + _phase_offset) * 0.085
	_item_world_pos.y = lerpf(_item_world_pos.y, ground_y + hover_height + bob, 1.0 - exp(-10.0 * delta))
	_item_pivot.global_position = _item_world_pos
	_item_pivot.rotation.y += delta * (4.8 if style == PickupStyle.GOLD_COIN else 2.4)
	_item_pivot.scale = Vector3.ONE * visual_scale
	_update_shadow()
	_light.global_position = _item_world_pos
	_light.light_energy = (1.15 + 0.25 * sin(_elapsed * 4.0)) * visual_scale

	if player != null and _idle_elapsed >= min_idle_before_magnet:
		var flat_dist := Vector2(
			player.global_position.x - _item_world_pos.x,
			player.global_position.z - _item_world_pos.z
		).length()
		var eff_magnet := magnet_radius
		var relics := player.get_node_or_null(^"RelicLoadout") as RelicLoadoutComponent
		if relics:
			eff_magnet += relics.xp_magnet_radius_bonus
		if flat_dist <= eff_magnet:
			collect()


func _tick_lift(player: Player3D, target_pos: Vector3) -> void:
	var k := _elapsed - _collect_start_time
	var t := clampf(k / LIFT_DURATION, 0.0, 1.0)
	var lift := _out_cubic(t)
	_item_world_pos = _collect_origin + Vector3(0.0, 0.36 * lift, 0.0)
	_item_pivot.global_position = _item_world_pos
	_item_pivot.rotation.y += 0.14
	# Sprite Fusion anticipation stretch: narrow horizontally, tall vertically.
	var sx := (1.0 - 0.15 * lift) * visual_scale
	var sy := (1.0 + 0.22 * lift) * visual_scale
	_item_pivot.scale = Vector3(sx, sy, sx)
	_light.global_position = _item_world_pos
	_light.light_energy = (1.5 + 0.6 * lift) * visual_scale

	if k >= LIFT_DURATION:
		_state = State.FLY
		if player == null and target_pos == Vector3.ZERO:
			_pop(null)


func _tick_fly(player: Player3D, target_pos: Vector3) -> void:
	var k := _elapsed - _collect_start_time - LIFT_DURATION
	var lin := clampf(k / FLY_DURATION, 0.0, 1.0)
	# Exact Sprite Fusion acceleration curve: u = pow(lin, 2.2) along quadratic Bezier.
	var u := pow(lin, 2.2)
	var start_pos := _collect_origin + Vector3(0.0, 0.36, 0.0)
	var end_pos := target_pos if player != null else start_pos + Vector3(0.0, 0.6, 0.0)
	var dist := start_pos.distance_to(end_pos)
	var mid_pos := (start_pos + end_pos) * 0.5
	mid_pos.y = maxf(start_pos.y, end_pos.y) + maxf(0.75, dist * 0.32)

	var one_m := 1.0 - u
	_item_world_pos = one_m * one_m * start_pos + 2.0 * one_m * u * mid_pos + u * u * end_pos
	_item_pivot.global_position = _item_world_pos
	_item_pivot.rotation.y += 0.28
	var sc := (1.0 - 0.25 * lin) * visual_scale
	_item_pivot.scale = Vector3.ONE * sc
	_light.global_position = _item_world_pos
	_light.light_energy = (1.8 + 1.2 * lin) * visual_scale

	_trail_points.push_front(_item_world_pos)
	if _trail_points.size() > MAX_TRAIL_POINTS:
		_trail_points.pop_back()

	if lin >= 1.0:
		_pop(player)


func _pop(player: Player3D) -> void:
	if _state == State.POPPED:
		return
	_state = State.POPPED
	_pop_time = _elapsed
	_shadow_mesh.visible = false
	_glint_mesh.visible = false
	for orb in _orbit_meshes:
		orb.visible = false

	if not _xp_awarded:
		_xp_awarded = true
		AudioManager.play_sfx(self, &"xp_pickup")
		if player != null and player.experience and xp_amount > 0.0:
			player.experience.add_xp(xp_amount)
		collected.emit(xp_amount)

	_add_camera_trauma(0.05)
	_spawn_ring(_item_world_pos, 1.15 * visual_scale, 0.40)

	# Radial 4-point cross-star sparks that coast briefly then boomerang into player!
	var burst_colors: Array[Color] = [_palette[0], _palette[1], _palette[2]]
	for i in spark_count:
		var azim := (float(i) / float(spark_count)) * TAU + randf_range(-0.22, 0.22)
		var elev := randf_range(-0.35, 0.85)
		var spd := randf_range(2.6, 5.2)
		var vel := Vector3(
			cos(azim) * cos(elev) * spd,
			sin(elev) * spd + 0.9,
			sin(azim) * cos(elev) * spd
		)
		var col: Color = burst_colors[randi() % burst_colors.size()]
		_spawn_homing_spark(_item_world_pos, vel, randf_range(0.68, 0.98), randf_range(0.14, 0.24) * visual_scale, col)


func _tick_popped() -> void:
	var k := _elapsed - _pop_time
	if not _trail_points.is_empty():
		_trail_points.pop_back()

	# Sprite Fusion pop squash-then-stretch white flash (0..0.10s).
	if k < 0.10:
		_item_pivot.visible = true
		_item_pivot.global_position = _item_world_pos
		if k < 0.05:
			_item_pivot.scale = Vector3(1.5, 0.6, 1.5) * visual_scale
			_item_mat.set_shader_parameter(&"flash_white", 0.35)
		else:
			_item_pivot.scale = Vector3(0.7, 1.45, 0.7) * visual_scale
			_item_mat.set_shader_parameter(&"flash_white", 1.0)
	else:
		_item_pivot.visible = false

	# Shrinking pure-white HDR core sphere (0..0.08s).
	if k < 0.09:
		var f := 1.0 - (k / 0.09)
		_pop_core_mesh.visible = true
		_pop_core_mesh.global_position = _item_world_pos
		_pop_core_mesh.scale = Vector3.ONE * maxf(0.15, f * 0.42) * visual_scale
		_pop_core_mat.albedo_color.a = f
	else:
		_pop_core_mesh.visible = false

	# Fading warm glow (0..0.32s).
	if k < 0.32:
		_light.visible = true
		_light.global_position = _item_world_pos
		_light.light_energy = 3.0 * (1.0 - k / 0.32) * visual_scale
	else:
		_light.visible = false


func _update_orbit_and_glint() -> void:
	var alive := _state != State.POPPED
	for i in _orbit_meshes.size():
		var om := _orbit_meshes[i]
		om.visible = alive
		if not alive:
			continue
		var a := _elapsed * 2.6 + float(i) * PI + _phase_offset
		var r := 0.36 * visual_scale
		var offset := Vector3(cos(a) * r, sin(a * 1.0) * 0.10 * visual_scale, sin(a) * r)
		om.global_position = _item_world_pos + offset
		var pulse := 0.78 + 0.22 * sin(a * 2.0)
		om.scale = Vector3.ONE * (0.14 * visual_scale * pulse)

	if not alive:
		_glint_mesh.visible = false
		return

	# Periodic 1.3s facet glint star (pickup.ts lines 128-129).
	var gl := fposmod(_elapsed + 0.4 + _phase_offset, 1.3) / 1.3
	if gl < 0.22:
		var glint_k := sin((gl / 0.22) * PI)
		_glint_mesh.visible = true
		var cam := get_viewport().get_camera_3d()
		var offset := Vector3(-0.10, 0.12, 0.10) * visual_scale
		if cam:
			offset = (-cam.global_basis.x * 0.10 + cam.global_basis.y * 0.12 + cam.global_basis.z * 0.14) * visual_scale
		_glint_mesh.global_position = _item_world_pos + offset
		_glint_mesh.scale = Vector3.ONE * (0.28 * glint_k * visual_scale)
	else:
		_glint_mesh.visible = false


func _update_shadow() -> void:
	var h := clampf((_item_world_pos.y - ground_y) / 1.4, 0.0, 1.0)
	var r := (1.0 - 0.35 * h) * visual_scale
	_shadow_mesh.visible = true
	_shadow_mesh.global_position = Vector3(_item_world_pos.x, ground_y + 0.025, _item_world_pos.z)
	_shadow_mesh.scale = Vector3(r, 1.0, r)
	_shadow_mat.albedo_color.a = clampf(0.68 - 0.36 * h, 0.12, 0.75)


func _update_trail_ribbon() -> void:
	if _trail_points.size() < 2:
		_trail_mesh.visible = false
		return
	_trail_mesh.visible = true
	_trail_mesh.global_position = Vector3.ZERO
	_trail_mesh.global_basis = Basis.IDENTITY

	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var count := _trail_points.size()
	var half_w := 0.056 * visual_scale

	for plane_idx in 2:
		var base_v := verts.size()
		var prev_side := Vector3.ZERO
		for i in count:
			var u := float(i) / float(count - 1)
			var tangent: Vector3
			if i == 0:
				tangent = _trail_points[0] - _trail_points[1]
			elif i == count - 1:
				tangent = _trail_points[count - 2] - _trail_points[count - 1]
			else:
				tangent = _trail_points[i - 1] - _trail_points[i + 1]
			var t_dir := tangent.normalized() if tangent.length_squared() > 0.00001 else Vector3.UP
			var ref := Vector3.UP if absf(t_dir.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
			var sa := t_dir.cross(ref).normalized()
			var sb := t_dir.cross(sa).normalized()
			var side := sa if plane_idx == 0 else sb
			if prev_side.length_squared() > 0.0 and side.dot(prev_side) < 0.0:
				side = -side
			prev_side = side

			var w := half_w * lerpf(1.0, 0.25, u)
			verts.append(_trail_points[i] - side * w)
			verts.append(_trail_points[i] + side * w)
			uvs.append(Vector2(u, 0.0))
			uvs.append(Vector2(u, 1.0))
		for i in range(count - 1):
			var v := base_v + i * 2
			indices.append_array([v, v + 1, v + 2, v + 1, v + 3, v + 2])

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = indices
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_trail_mesh.mesh = m


func _spawn_ring(world_pos: Vector3, diameter: float, dur: float) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _quad_mesh_cache
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = RING_SHADER
	mat.set_shader_parameter(&"early_color", _palette[0])
	mat.set_shader_parameter(&"late_color", _palette[2])
	mat.set_shader_parameter(&"rim_color", _palette[3])
	mi.material_override = mat
	add_child(mi)
	mi.global_position = world_pos
	mi.scale = Vector3.ONE * diameter

	var rw := RingWave.new()
	rw.node = mi
	rw.mat = mat
	rw.spawn_time = _elapsed
	rw.duration = dur
	_rings.append(rw)


func _update_rings() -> void:
	var cam := get_viewport().get_camera_3d()
	for i in range(_rings.size() - 1, -1, -1):
		var rw := _rings[i]
		var k := (_elapsed - rw.spawn_time) / rw.duration
		if k >= 1.0:
			rw.node.queue_free()
			_rings.remove_at(i)
			continue
		rw.mat.set_shader_parameter(&"progress", clampf(k, 0.0, 1.0))
		if cam:
			rw.node.global_basis = cam.global_basis


func _spawn_homing_spark(world_pos: Vector3, velocity: Vector3, life: float, size: float, col: Color) -> void:
	var sp := HomingSpark.new()
	sp.pos = world_pos
	sp.vel = velocity
	sp.life = life
	sp.max_life = life
	sp.size = size

	var mi := _make_star_quad(col, 2.5)
	add_child(mi)
	mi.global_position = world_pos
	mi.scale = Vector3.ONE * size
	sp.node = mi
	sp.mat = mi.material_override as ShaderMaterial

	# 3 compact trailing sparkle dots following each homing spark (pickup.ts line 146).
	for j in 3:
		var dot_col: Color = _palette[2] if j == 0 else _palette[3]
		var dm := _make_star_quad(dot_col, 1.8)
		add_child(dm)
		dm.global_position = world_pos
		dm.scale = Vector3.ONE * (size * (0.58 - float(j) * 0.14))
		sp.trail_dots.append(dm)
		sp.trail_mats.append(dm.material_override as ShaderMaterial)

	_sparks.append(sp)


func _update_sparks(delta: float, target_pos: Vector3) -> void:
	var has_target := target_pos != Vector3.ZERO
	for i in range(_sparks.size() - 1, -1, -1):
		var sp := _sparks[i]
		var age := sp.max_life - sp.life
		sp.trail_pos.push_front(sp.pos)
		if sp.trail_pos.size() > 4:
			sp.trail_pos.pop_back()

		sp.life -= delta
		if sp.life <= 0.0:
			_free_spark(sp)
			_sparks.remove_at(i)
			continue

		if has_target and age > 0.12:
			var to_target := target_pos - sp.pos
			var d := to_target.length()
			if d < 0.34:
				_free_spark(sp)
				_sparks.remove_at(i)
				# Every 3rd absorbed spark triggers a mini ring + rising motes (pickup.ts lines 81-82)!
				if _absorbed_sparks % 3 == 0:
					_spawn_ring(target_pos, 0.72 * visual_scale, 0.32)
				_absorbed_sparks += 1
				for j in 2:
					var mote_col: Color = _palette[1] if (randi() % 2 == 0) else _palette[2]
					_spawn_mote(
						target_pos + Vector3(randf_range(-0.35, 0.35), randf_range(-0.3, 0.35), randf_range(-0.35, 0.35)),
						Vector3(randf_range(-0.45, 0.45), randf_range(0.9, 2.2), randf_range(-0.45, 0.45)),
						randf_range(0.38, 0.75),
						randf_range(0.10, 0.18) * visual_scale,
						mote_col
					)
				continue
			var dir := to_target / maxf(d, 0.001)
			var want_speed := 6.5 + 16.0 * age
			var steer := minf(1.0, delta * (3.5 + 22.0 * age))
			sp.vel += (dir * want_speed - sp.vel) * steer
		else:
			sp.vel -= sp.vel * (3.0 * delta)
			sp.vel.y -= 1.8 * delta

		sp.pos += sp.vel * delta
		var k := clampf(sp.life / sp.max_life, 0.0, 1.0)
		sp.node.global_position = sp.pos
		sp.node.scale = Vector3.ONE * (sp.size * minf(1.0, k * 3.0))
		sp.mat.set_shader_parameter(&"opacity", clampf(k * 2.2, 0.0, 1.0))

		for j in sp.trail_dots.size():
			var idx := mini(j + 1, sp.trail_pos.size() - 1)
			if idx >= 0 and idx < sp.trail_pos.size():
				sp.trail_dots[j].global_position = sp.trail_pos[idx]
				sp.trail_mats[j].set_shader_parameter(&"opacity", (1.0 - float(j + 1) / 4.0) * k)


func _free_spark(sp: HomingSpark) -> void:
	if is_instance_valid(sp.node):
		sp.node.queue_free()
	for dm in sp.trail_dots:
		if is_instance_valid(dm):
			dm.queue_free()


func _spawn_mote(world_pos: Vector3, velocity: Vector3, life: float, size: float, col: Color) -> void:
	var m := RisingMote.new()
	m.pos = world_pos
	m.vel = velocity
	m.life = life
	m.max_life = life
	m.size = size

	var mi := _make_star_quad(col, 2.2)
	add_child(mi)
	mi.global_position = world_pos
	mi.scale = Vector3.ONE * size
	m.node = mi
	m.mat = mi.material_override as ShaderMaterial
	_motes.append(m)


func _update_motes(delta: float) -> void:
	for i in range(_motes.size() - 1, -1, -1):
		var m := _motes[i]
		m.life -= delta
		if m.life <= 0.0:
			m.node.queue_free()
			_motes.remove_at(i)
			continue
		m.vel.x -= m.vel.x * 1.5 * delta
		m.vel.z -= m.vel.z * 1.5 * delta
		m.pos += m.vel * delta
		var k := clampf(m.life / m.max_life, 0.0, 1.0)
		var twinkle := 0.6 + 0.4 * sin(m.life * 30.0)
		m.node.global_position = m.pos
		m.node.scale = Vector3.ONE * (m.size * clampf(k * 1.5, 0.2, 1.0))
		m.mat.set_shader_parameter(&"opacity", clampf(k * twinkle * 1.2, 0.0, 1.0))


func _build_visuals() -> void:
	_item_pivot = Node3D.new()
	add_child(_item_pivot)
	_item_pivot.global_position = _item_world_pos

	_item_mesh = MeshInstance3D.new()
	match style:
		PickupStyle.EMERALD_ORB:
			_item_mesh.mesh = _orb_mesh_cache
		PickupStyle.GOLD_COIN:
			_item_mesh.mesh = _coin_mesh_cache
			_item_mesh.rotation.x = PI * 0.5
		_:
			_item_mesh.mesh = _gem_mesh_cache
	_item_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_item_mat = ShaderMaterial.new()
	_item_mat.shader = CRYSTAL_SHADER
	_item_mat.set_shader_parameter(&"col_white", _palette[0])
	_item_mat.set_shader_parameter(&"col_hi", _palette[1])
	_item_mat.set_shader_parameter(&"col_li", _palette[2])
	_item_mat.set_shader_parameter(&"col_mi", _palette[3])
	_item_mat.set_shader_parameter(&"col_dk", _palette[4])
	_item_mat.set_shader_parameter(&"col_outline", _palette[5])
	_item_mesh.material_override = _item_mat
	_item_pivot.add_child(_item_mesh)

	# Ground contact shadow disc.
	_shadow_mesh = MeshInstance3D.new()
	_shadow_mesh.mesh = _shadow_mesh_cache
	_shadow_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shadow_mat = StandardMaterial3D.new()
	_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shadow_mat.albedo_color = Color(0.043, 0.031, 0.078, 0.62)
	_shadow_mesh.material_override = _shadow_mat
	add_child(_shadow_mesh)

	# Periodic 4-point facet glint star.
	_glint_mesh = _make_star_quad(_palette[0], 2.8)
	_glint_mesh.visible = false
	_glint_mat = _glint_mesh.material_override as ShaderMaterial
	add_child(_glint_mesh)

	# Two orbiting sparkle motes.
	for i in 2:
		var om := _make_star_quad(_palette[1] if i == 0 else _palette[2], 2.3)
		add_child(om)
		_orbit_meshes.append(om)

	# Pop white core flash orb.
	_pop_core_mesh = MeshInstance3D.new()
	_pop_core_mesh.mesh = _pop_orb_mesh_cache
	_pop_core_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pop_core_mesh.visible = false
	_pop_core_mat = StandardMaterial3D.new()
	_pop_core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_pop_core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_pop_core_mat.no_depth_test = true
	_pop_core_mat.albedo_color = Color(_palette[0].r * 3.0, _palette[0].g * 3.0, _palette[0].b * 3.0, 1.0)
	_pop_core_mesh.material_override = _pop_core_mat
	add_child(_pop_core_mesh)

	# Bezier flight ribbon trail.
	_trail_mesh = MeshInstance3D.new()
	_trail_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail_mesh.visible = false
	_trail_mat = ShaderMaterial.new()
	_trail_mat.shader = TRAIL_SHADER
	_trail_mat.set_shader_parameter(&"head_color", _palette[1])
	_trail_mat.set_shader_parameter(&"mid_color", _palette[2])
	_trail_mat.set_shader_parameter(&"tail_color", _palette[3])
	_trail_mesh.material_override = _trail_mat
	add_child(_trail_mesh)

	# Subtle warm/colored OmniLight3D with low specular to avoid glossy hotspots.
	_light = OmniLight3D.new()
	_light.light_color = _palette[2]
	_light.light_energy = 1.2 * visual_scale
	_light.light_specular = 0.14
	_light.omni_range = 2.8
	_light.omni_attenuation = 1.6
	_light.shadow_enabled = false
	add_child(_light)
	_light.global_position = _item_world_pos


func _make_star_quad(col: Color, hdr: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _quad_mesh_cache
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = STAR_SHADER
	mat.set_shader_parameter(&"star_color", col)
	mat.set_shader_parameter(&"core_color", _palette[0])
	mat.set_shader_parameter(&"hdr_boost", hdr)
	mi.material_override = mat
	return mi


func _find_player() -> Player3D:
	if not is_inside_tree():
		return null
	var node := get_tree().get_first_node_in_group(&"player")
	return node as Player3D if node is Player3D else null


func _get_target_chest(player: Player3D) -> Vector3:
	if not is_instance_valid(player):
		return Vector3.ZERO
	return player.global_position + Vector3(0.0, 1.0, 0.0)


func _add_camera_trauma(amount: float) -> void:
	if not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	var cur: Node = cam
	while cur != null:
		if cur.has_method(&"add_trauma"):
			cur.call(&"add_trauma", amount)
			return
		cur = cur.get_parent()


static func _get_palette(s: PickupStyle) -> Array[Color]:
	match s:
		PickupStyle.CYAN_GEM:
			return PALETTE_CYAN
		PickupStyle.EMERALD_ORB:
			return PALETTE_EMERALD
		_:
			return PALETTE_GOLD


static func _out_cubic(t: float) -> float:
	var u := 1.0 - clampf(t, 0.0, 1.0)
	return 1.0 - u * u * u


static func _ensure_shared_meshes() -> void:
	if _gem_mesh_cache == null:
		_gem_mesh_cache = _build_gem_mesh()
	if _orb_mesh_cache == null:
		_orb_mesh_cache = SphereMesh.new()
		_orb_mesh_cache.radius = 0.16
		_orb_mesh_cache.height = 0.32
		_orb_mesh_cache.radial_segments = 10
		_orb_mesh_cache.rings = 5
	if _coin_mesh_cache == null:
		_coin_mesh_cache = CylinderMesh.new()
		_coin_mesh_cache.top_radius = 0.17
		_coin_mesh_cache.bottom_radius = 0.17
		_coin_mesh_cache.height = 0.055
		_coin_mesh_cache.radial_segments = 14
	if _quad_mesh_cache == null:
		_quad_mesh_cache = QuadMesh.new()
		_quad_mesh_cache.size = Vector2.ONE
	if _shadow_mesh_cache == null:
		_shadow_mesh_cache = CylinderMesh.new()
		_shadow_mesh_cache.top_radius = 0.20
		_shadow_mesh_cache.bottom_radius = 0.20
		_shadow_mesh_cache.height = 0.01
		_shadow_mesh_cache.radial_segments = 14
	if _pop_orb_mesh_cache == null:
		_pop_orb_mesh_cache = SphereMesh.new()
		_pop_orb_mesh_cache.radius = 0.5
		_pop_orb_mesh_cache.height = 1.0
		_pop_orb_mesh_cache.radial_segments = 10
		_pop_orb_mesh_cache.rings = 5


## Builds a crisp flat-shaded 6-sided faceted diamond crystal matching Sprite
## Fusion's `gem` silhouette (shorter crown, longer tapered lower point).
static func _build_gem_mesh() -> ArrayMesh:
	var sides := 6
	var top := Vector3(0.0, 0.23, 0.0)
	var bot := Vector3(0.0, -0.27, 0.0)
	var girdle_y := 0.06
	var girdle_r := 0.165

	var ring: Array[Vector3] = []
	for i in sides:
		var a := (float(i) / float(sides)) * TAU
		ring.append(Vector3(cos(a) * girdle_r, girdle_y, sin(a) * girdle_r))

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	for i in sides:
		var a := ring[i]
		var b := ring[(i + 1) % sides]
		# Upper crown facet (clockwise from outside = front face in Godot, outward flat normal).
		var n_up := (b - top).cross(a - top).normalized()
		verts.append_array([top, a, b])
		norms.append_array([n_up, n_up, n_up])
		# Lower pavilion facet (clockwise from outside = front face in Godot, outward flat normal).
		var n_dn := (a - bot).cross(b - bot).normalized()
		verts.append_array([bot, b, a])
		norms.append_array([n_dn, n_dn, n_dn])

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh
