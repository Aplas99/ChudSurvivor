class_name ArcaneVolley3D
extends Node3D

## Auxiliary Projectile Weapon: Homing Blade Volley.
## Occupies the player's single Projectile Aux slot (mutually exclusive with
## Frost Orbit). Periodically fires glowing 3D daggers at nearby enemies,
## scaling count with `bonus_projectiles`, damage with `passive_power_multiplier`,
## and full Dual Elemental Infusions from CardLoadoutComponent.

const BASE_INTERVAL := 1.15
const MIN_INTERVAL := 0.35
const BASE_PROJECTILES := 2
const BASE_DAMAGE := 11.0
const PROJECTILE_SPEED := 16.5
const RANGE := 14.0
const HIT_RADIUS := 0.72

class ActiveBolt extends RefCounted:
	var node: MeshInstance3D
	var target: Node3D
	var pos: Vector3
	var vel: Vector3
	var life: float
	var damage: float
	var elements: Array

var player: Player3D
var level: int = 1

var _fire_timer: float = 0.25
var _bolts: Array[ActiveBolt] = []
var _bolt_mesh: PrismMesh


func _ready() -> void:
	_bolt_mesh = PrismMesh.new()
	_bolt_mesh.size = Vector3(0.18, 0.52, 0.12)


func _exit_tree() -> void:
	for b in _bolts:
		if is_instance_valid(b.node):
			b.node.queue_free()
	_bolts.clear()


func configure(owner_player: Player3D, ability_level: int = 1) -> void:
	player = owner_player
	level = maxi(ability_level, 1)


func _physics_process(delta: float) -> void:
	if not is_instance_valid(player) or (player.health and player.health.is_dead()):
		return

	var ts := player.time.scale if player.time else 1.0
	var dt := delta * ts
	_tick_bolts(dt)

	_fire_timer -= dt
	if _fire_timer <= 0.0:
		var interval := maxf(BASE_INTERVAL - float(level - 1) * 0.08, MIN_INTERVAL)
		_fire_timer = interval
		_fire_volley()


func get_projectile_count() -> int:
	var bonus := player.cards.bonus_projectiles if (player and player.cards) else 0
	return maxi(BASE_PROJECTILES + (level - 1) + bonus, 1)


func _get_damage() -> float:
	var pwr := player.cards.get_effective_passive_power() if (player and player.cards) else 1.0
	return (BASE_DAMAGE + float(level - 1) * 4.0) * pwr


func _fire_volley() -> void:
	var targets := _find_nearest_enemies(get_projectile_count())
	if targets.is_empty():
		return

	var fx_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root
	if fx_parent == null:
		return

	var infusions: Array = player.cards.get_ability_infusions(&"arcane_volley") if player.cards else []
	var info := InfusionRegistry.resolve(infusions)
	var bolt_color: Color = info["color"] if not infusions.is_empty() else Color(1.6, 1.4, 2.8, 1.0)
	var count := get_projectile_count()
	var dmg := _get_damage()

	for i in count:
		var tgt: Node3D = targets[i % targets.size()]
		var spawn_pos := player.global_position + Vector3(0.0, 1.15, 0.0)
		var to_tgt := (tgt.global_position + Vector3(0.0, 0.95, 0.0) - spawn_pos)
		var dir := to_tgt.normalized() if to_tgt.length_squared() > 0.001 else player.facing_dir
		# Fan angle spread when multiple daggers share targets
		var spread := (float(i) - float(count - 1) * 0.5) * 0.14
		dir = dir.rotated(Vector3.UP, spread).normalized()

		var mi := MeshInstance3D.new()
		mi.mesh = _bolt_mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(bolt_color.r * 1.8, bolt_color.g * 1.8, bolt_color.b * 1.8, 1.0)
		mi.material_override = mat
		fx_parent.add_child(mi)
		mi.global_position = spawn_pos

		var bolt := ActiveBolt.new()
		bolt.node = mi
		bolt.target = tgt
		bolt.pos = spawn_pos
		bolt.vel = dir * PROJECTILE_SPEED
		bolt.life = 1.45
		bolt.damage = dmg
		bolt.elements = infusions.duplicate()
		_bolts.append(bolt)


func _tick_bolts(dt: float) -> void:
	var hit_sq := HIT_RADIUS * HIT_RADIUS
	var fx_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root

	for i in range(_bolts.size() - 1, -1, -1):
		var b := _bolts[i]
		b.life -= dt
		if b.life <= 0.0 or not is_instance_valid(b.node):
			if is_instance_valid(b.node):
				b.node.queue_free()
			_bolts.remove_at(i)
			continue

		# Gentle homing toward target if still alive
		if is_instance_valid(b.target):
			var thc := b.target.get_node_or_null(^"HealthComponent") as HealthComponent
			if thc == null or not thc.is_dead():
				var desired := (b.target.global_position + Vector3(0.0, 0.95, 0.0) - b.pos).normalized() * PROJECTILE_SPEED
				b.vel = b.vel.lerp(desired, clampf(dt * 8.0, 0.0, 1.0))

		b.pos += b.vel * dt
		b.node.global_position = b.pos
		if b.vel.length_squared() > 0.01:
			b.node.look_at(b.pos + b.vel.normalized(), Vector3.UP)
			b.node.rotate_object_local(Vector3.RIGHT, -PI * 0.5)

		var hit_enemy := _check_bolt_collision(b.pos, hit_sq)
		if hit_enemy != null:
			_on_bolt_hit(b, hit_enemy, fx_parent)
			b.node.queue_free()
			_bolts.remove_at(i)


func _check_bolt_collision(pos: Vector3, hit_sq: float) -> Node3D:
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if not (node is Node3D):
			continue
		var enemy := node as Node3D
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc == null or hc.is_dead():
			continue
		var center := enemy.global_position + Vector3(0.0, 0.95, 0.0)
		if pos.distance_squared_to(center) <= hit_sq:
			return enemy
	return null


func _on_bolt_hit(b: ActiveBolt, enemy: Node3D, fx_parent: Node) -> void:
	var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
	if hc == null or hc.is_dead():
		return

	var primary_elem: StringName = b.elements[0] if not b.elements.is_empty() else &"physical"
	var ctx := HitContext.create(player, &"arcane_volley", &"projectile", primary_elem, 0)
	if primary_elem != &"physical":
		ctx.status_element = primary_elem
		ctx.status_amount = 30.0 if primary_elem == &"frost" else 1.0

	hc.take_damage(b.damage, null)
	if fx_parent:
		var info := InfusionRegistry.resolve(b.elements)
		var tint: Color = info["color"] if not b.elements.is_empty() else Color(1.8, 1.5, 3.0, 1.0)
		HitSpark3D.spawn(fx_parent, b.pos, b.vel.normalized(), 0.85, tint)
		DamageNumber3D.spawn(fx_parent, enemy.global_position + Vector3(0.0, 1.25, 0.0), hc.last_damage_taken, 0.95)

	ReactionResolver.resolve_hit(player, enemy, hc.last_damage_taken, ctx)
	if not b.elements.is_empty():
		InfusionRegistry.apply_infusion_on_hit(player, enemy, hc.last_damage_taken, b.elements, ctx)


func _find_nearest_enemies(max_count: int) -> Array[Node3D]:
	var origin := player.global_position
	var max_sq := RANGE * RANGE
	var candidates: Array[Dictionary] = []
	for node in get_tree().get_nodes_in_group(&"enemies"):
		if not (node is Node3D):
			continue
		var enemy := node as Node3D
		var hc := enemy.get_node_or_null(^"HealthComponent") as HealthComponent
		if hc and hc.is_dead():
			continue
		var d_sq := origin.distance_squared_to(enemy.global_position)
		if d_sq <= max_sq:
			candidates.append({"node": enemy, "dist_sq": d_sq})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist_sq"]) < float(b["dist_sq"])
	)
	var out: Array[Node3D] = []
	for i in mini(max_count, candidates.size()):
		out.append(candidates[i]["node"] as Node3D)
	return out
