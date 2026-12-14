class_name ElectricParticles3D
extends Node3D

## Sprite Fusion-inspired 3D electric particles:
## - Mixed PLASMA (white -> cyan -> deep sky blue) and SPARKS (pale gold -> orange)
##   velocity-aligned streaks that bounce off the floor plane (`ground_y`).
## - Violet-tinted rising SMOKE puffs and expanding DUST puffs at impact.

const PLASMA_HDR: Array[Color] = [
	Color(3.6, 3.8, 4.2, 1.0), # #ffffff
	Color(1.4, 3.0, 3.6, 1.0), # #7ff3ff
	Color(0.22, 1.45, 2.2, 1.0), # #1ab8e6
]

const SPARK_HDR: Array[Color] = [
	Color(3.6, 3.3, 1.9, 1.0), # #fff3a6
	Color(3.4, 2.7, 1.0, 1.0), # #ffe26b
	Color(3.2, 1.45, 0.35, 1.0), # #ff8a2a
	Color(2.4, 0.75, 0.22, 1.0), # #f2561d
]

const SMOKE_COLOR := Color(0.28, 0.24, 0.36, 0.55)
const DUST_COLOR := Color(0.48, 0.43, 0.56, 0.5)

const GRAVITY := 14.5


class SparkParticle extends RefCounted:
	var mesh_node: MeshInstance3D
	var mat: StandardMaterial3D
	var pos: Vector3
	var vel: Vector3
	var life: float
	var max_life: float
	var is_plasma: bool


class PuffParticle extends RefCounted:
	var mesh_node: MeshInstance3D
	var mat: StandardMaterial3D
	var pos: Vector3
	var vel: Vector3
	var life: float
	var max_life: float
	var base_radius: float
	var is_smoke: bool
	var seed: float


var ground_y: float = 0.0
var _sparks: Array[SparkParticle] = []
var _puffs: Array[PuffParticle] = []
var _spark_box: BoxMesh
var _puff_sphere: SphereMesh
var _elapsed: float = 0.0


func _init() -> void:
	_spark_box = BoxMesh.new()
	_spark_box.size = Vector3(0.032, 0.032, 0.26)
	_puff_sphere = SphereMesh.new()
	_puff_sphere.radius = 0.5
	_puff_sphere.height = 1.0
	_puff_sphere.radial_segments = 8
	_puff_sphere.rings = 4


func spawn_spark(world_pos: Vector3, velocity: Vector3, life: float, is_plasma: bool = true) -> void:
	var sp := SparkParticle.new()
	sp.pos = world_pos
	sp.vel = velocity
	sp.life = life
	sp.max_life = maxf(life, 0.01)
	sp.is_plasma = is_plasma

	var mi := MeshInstance3D.new()
	mi.mesh = _spark_box
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = PLASMA_HDR[0] if is_plasma else SPARK_HDR[0]
	mi.material_override = mat
	add_child(mi)
	mi.global_position = world_pos
	sp.mesh_node = mi
	sp.mat = mat
	_sparks.append(sp)


func spawn_smoke(world_pos: Vector3, velocity: Vector3, life: float, radius: float = 0.28) -> void:
	_spawn_puff(world_pos, velocity, life, radius, true)


func spawn_dust(world_pos: Vector3, velocity: Vector3, life: float, radius: float = 0.2) -> void:
	_spawn_puff(world_pos, velocity, life, radius, false)


func _spawn_puff(world_pos: Vector3, velocity: Vector3, life: float, radius: float, is_smoke: bool) -> void:
	var pf := PuffParticle.new()
	pf.pos = world_pos
	pf.vel = velocity
	pf.life = life
	pf.max_life = maxf(life, 0.01)
	pf.base_radius = radius
	pf.is_smoke = is_smoke
	pf.seed = randf() * 100.0

	var mi := MeshInstance3D.new()
	mi.mesh = _puff_sphere
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = SMOKE_COLOR if is_smoke else DUST_COLOR
	mi.material_override = mat
	add_child(mi)
	mi.global_position = world_pos
	mi.scale = Vector3.ONE * (radius * 0.65)
	pf.mesh_node = mi
	pf.mat = mat
	_puffs.append(pf)


func has_active_particles() -> bool:
	return not _sparks.is_empty() or not _puffs.is_empty()


func step(dt: float) -> void:
	_elapsed += dt

	for i in range(_sparks.size() - 1, -1, -1):
		var sp := _sparks[i]
		sp.life -= dt
		if sp.life <= 0.0:
			sp.mesh_node.queue_free()
			_sparks.remove_at(i)
			continue

		sp.vel.y -= GRAVITY * dt
		sp.vel -= sp.vel * (2.2 * dt)
		var next_pos := sp.pos + sp.vel * dt
		if sp.vel.y < 0.0 and next_pos.y <= ground_y + 0.03:
			next_pos.y = ground_y + 0.03
			sp.vel.y = -sp.vel.y * 0.45
			sp.vel.x *= 0.7
			sp.vel.z *= 0.7
		sp.pos = next_pos

		var k := clampf(sp.life / sp.max_life, 0.0, 1.0)
		var col: Color
		if sp.is_plasma:
			col = PLASMA_HDR[0] if k > 0.5 else (PLASMA_HDR[1] if k > 0.25 else PLASMA_HDR[2])
		else:
			col = SPARK_HDR[0] if k > 0.6 else (SPARK_HDR[1] if k > 0.3 else SPARK_HDR[2])
		col.a = clampf(k * 1.4, 0.0, 1.0)
		sp.mat.albedo_color = col

		var speed := sp.vel.length()
		var streak_len := clampf(0.35 + speed * 0.16, 0.35, 2.2)
		sp.mesh_node.global_position = sp.pos
		if speed > 0.1:
			var dir := sp.vel / speed
			var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
			sp.mesh_node.global_basis = Basis.looking_at(dir, up_ref)
		sp.mesh_node.scale = Vector3(1.0, 1.0, streak_len)

	for i in range(_puffs.size() - 1, -1, -1):
		var pf := _puffs[i]
		pf.life -= dt
		if pf.life <= 0.0:
			pf.mesh_node.queue_free()
			_puffs.remove_at(i)
			continue

		var k := clampf(pf.life / pf.max_life, 0.0, 1.0)
		var age := 1.0 - k
		if pf.is_smoke:
			pf.vel.y += 1.4 * dt
			pf.vel.x += sin(_elapsed * 1.6 + pf.seed) * 0.6 * dt
			pf.vel.x -= pf.vel.x * 1.6 * dt
			pf.vel.z -= pf.vel.z * 1.6 * dt
			pf.vel.y -= pf.vel.y * 1.2 * dt
			pf.pos += pf.vel * dt
			var r := pf.base_radius * (0.65 + minf(1.0, age * 2.5) * 0.45 + age * 0.5)
			var a := minf(1.0, age * 10.0) * minf(1.0, k * 2.4) * 0.52
			pf.mesh_node.global_position = pf.pos
			pf.mesh_node.scale = Vector3.ONE * r
			pf.mat.albedo_color = Color(
				lerpf(0.32, 0.12, age),
				lerpf(0.26, 0.10, age),
				lerpf(0.46, 0.15, age),
				a
			)
		else:
			pf.vel -= pf.vel * (4.0 * dt)
			pf.vel.y += 0.35 * dt
			pf.pos += pf.vel * dt
			var r := pf.base_radius * (0.6 + age * 1.0)
			pf.mesh_node.global_position = pf.pos
			pf.mesh_node.scale = Vector3.ONE * r
			pf.mat.albedo_color = Color(DUST_COLOR.r, DUST_COLOR.g, DUST_COLOR.b, pow(k, 1.3) * 0.55)
