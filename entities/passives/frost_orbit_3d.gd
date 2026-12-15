class_name FrostOrbit3D
extends Node3D

## Passive Ability 1: Orbiting Frost Crystals.
## Circles the player autonomously without interrupting manual ATTACK/BLOCK/DODGE
## states or triggering player hit-stop. Deals Frost damage and builds deterministic
## Chill -> Freeze so Combo 3 finishers can detonate SHATTER.
## Scales with `bonus_projectiles` (extra orbiting crystals), `passive_power_multiplier`,
## and `passive_radius_flat`.

const BASE_ORBS := 2
const BASE_RADIUS := 2.35
const BASE_ANGULAR_SPEED := 2.85
const BASE_DAMAGE := 9.0
const CHILL_PER_HIT := 40.0
const HIT_RADIUS := 0.78
const PER_TARGET_COOLDOWN := 0.45

var player: Player3D
var level: int = 1

var _angle: float = 0.0
var _orbs: Array[MeshInstance3D] = []
var _orb_mesh: ArrayMesh
var _orb_mat: StandardMaterial3D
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
		var local_pos := Vector3(cos(a) * radius, 1.0 + sin(_elapsed * 3.5 + float(i)) * 0.14, sin(a) * radius)
		_orbs[i].position = local_pos
		_orbs[i].rotation.y = -a + _elapsed * 2.4
		_check_orb_hits(_orbs[i].global_position)


func _get_orb_count() -> int:
	var bonus := player.cards.bonus_projectiles if (player and player.cards) else 0
	return maxi(BASE_ORBS + (level - 1) + bonus, 1)


func _get_radius() -> float:
	var bonus_r := player.cards.passive_radius_flat if (player and player.cards) else 0.0
	return BASE_RADIUS + bonus_r + float(level - 1) * 0.18


func _get_damage() -> float:
	var pwr := player.cards.passive_power_multiplier if (player and player.cards) else 1.0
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
		if fx_parent:
			var dir := (enemy_center - orb_pos).normalized()
			HitSpark3D.spawn(fx_parent, enemy_center, dir, 0.8, Color(0.75, 2.2, 3.6, 1.0))
			DamageNumber3D.spawn(fx_parent, enemy_center + Vector3(0.0, 0.35, 0.0), hc.last_damage_taken, 0.9)
		ReactionResolver.resolve_hit(player, enemy, hc.last_damage_taken, ctx)


func _sync_orb_count() -> void:
	var desired := _get_orb_count()
	while _orbs.size() < desired:
		var mi := MeshInstance3D.new()
		mi.mesh = _orb_mesh
		mi.material_override = _orb_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_orbs.append(mi)
	while _orbs.size() > desired:
		var extra: MeshInstance3D = _orbs.pop_back()
		if is_instance_valid(extra):
			extra.queue_free()


func _build_shared_assets() -> void:
	# Faceted octahedral frost crystal built in code.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0.0, 0.30, 0.0)
	var bot := Vector3(0.0, -0.30, 0.0)
	var ring := [
		Vector3(0.18, 0.0, 0.0),
		Vector3(0.0, 0.0, 0.18),
		Vector3(-0.18, 0.0, 0.0),
		Vector3(0.0, 0.0, -0.18),
	]
	for i in 4:
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		st.add_vertex(top); st.add_vertex(a); st.add_vertex(b)
		st.add_vertex(bot); st.add_vertex(b); st.add_vertex(a)
	st.generate_normals()
	_orb_mesh = st.commit()

	_orb_mat = StandardMaterial3D.new()
	_orb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_orb_mat.albedo_color = Color(0.65, 2.2, 3.6, 1.0)
