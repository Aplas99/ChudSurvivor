class_name FloorPowerup3D
extends Node3D

## Temporary Megabonk-style 3D floor powerup orb dropped by Brutes/Bosses or
## dungeon waves. Walking within pickup_radius activates the buff immediately:
##   - &"xp_vacuum":  Pulls all XP crystals on the map to the player.
##   - &"frenzy":     10s +60% Attack Speed & +35% Move Speed.
##   - &"mana_surge": 10s 0 MP skills + rapid MP refill.
##   - &"shield":     12s Aegis overshield absorbing up to 60% Max HP damage.

signal picked_up(buff_id: StringName)

const ALL_POWERUPS: Array[StringName] = [&"xp_vacuum", &"frenzy", &"mana_surge", &"shield"]
const PICKUP_RADIUS := 1.85
const LIFETIME := 28.0

@export var powerup_id: StringName = &"frenzy"

var _elapsed: float = 0.0
var _collected: bool = false
var _orb: MeshInstance3D
var _ring: MeshInstance3D
var _label: Label3D
var _base_y: float = 0.65


static func spawn(parent: Node, world_pos: Vector3, kind: StringName = &"") -> FloorPowerup3D:
	if parent == null:
		return null
	var chosen := kind
	if chosen.is_empty():
		chosen = ALL_POWERUPS[randi() % ALL_POWERUPS.size()]
	var p := FloorPowerup3D.new()
	p.powerup_id = chosen
	parent.add_child(p)
	p.global_position = Vector3(world_pos.x, world_pos.y + 0.05, world_pos.z)
	return p


static func get_display_name(kind: StringName) -> String:
	match kind:
		&"xp_vacuum": return "XP VACUUM"
		&"frenzy": return "FRENZY"
		&"mana_surge": return "MANA SURGE"
		&"shield": return "AEGIS SHIELD"
	return "POWERUP"


static func get_color(kind: StringName) -> Color:
	match kind:
		&"xp_vacuum": return Color(1.0, 0.84, 0.24, 1.0)
		&"frenzy": return Color(1.0, 0.36, 0.18, 1.0)
		&"mana_surge": return Color(0.28, 0.64, 1.0, 1.0)
		&"shield": return Color(0.32, 0.96, 0.68, 1.0)
	return Color.WHITE


func _ready() -> void:
	add_to_group(&"floor_powerups")
	_build_visuals()


func _process(delta: float) -> void:
	if _collected:
		return
	_elapsed += delta
	if _elapsed >= LIFETIME:
		queue_free()
		return

	if _orb:
		_orb.position.y = _base_y + sin(_elapsed * 3.8) * 0.14
		_orb.rotation.y += delta * 2.4
	if _ring:
		_ring.rotation.y -= delta * 1.8

	var player := get_tree().get_first_node_in_group(&"player") as Player3D
	if player != null and (player.health == null or not player.health.is_dead()):
		var flat := Vector2(player.global_position.x - global_position.x, player.global_position.z - global_position.z)
		if flat.length() <= PICKUP_RADIUS:
			collect_by(player)


func collect_by(player: Player3D) -> void:
	if _collected or player == null:
		return
	_collected = true
	if player.powerups:
		player.powerups.activate_powerup(powerup_id)
	var fx_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root
	if fx_parent:
		var col := get_color(powerup_id)
		PulseIndicator3D.spawn(fx_parent, player.global_position + Vector3(0.0, 1.15, 0.0), Color(col.r * 2.5, col.g * 2.5, col.b * 2.5, 1.0), get_display_name(powerup_id), 1.55)
	picked_up.emit(powerup_id)
	queue_free()


func _build_visuals() -> void:
	var col := get_color(powerup_id)

	_orb = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.26
	sphere.height = 0.52
	_orb.mesh = sphere
	_orb.position = Vector3(0.0, _base_y, 0.0)
	_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(col.r * 2.2, col.g * 2.2, col.b * 2.2, 1.0)
	_orb.material_override = mat
	add_child(_orb)

	_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.50
	_ring.mesh = torus
	_ring.position = Vector3(0.0, 0.12, 0.0)
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.albedo_color = Color(col.r * 1.8, col.g * 1.8, col.b * 1.8, 0.78)
	_ring.material_override = rmat
	add_child(_ring)

	_label = Label3D.new()
	_label.text = get_display_name(powerup_id)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.font_size = 34
	_label.outline_size = 10
	_label.pixel_size = 0.005
	_label.modulate = col
	_label.outline_modulate = Color(0.04, 0.02, 0.06, 1.0)
	_label.position = Vector3(0.0, 1.25, 0.0)
	add_child(_label)
