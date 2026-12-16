class_name RelicShrine3D
extends Node3D

## Megabonk-style 3D Dungeon Relic Shrine / Chest placed on walkable GridMap
## side rooms & altars. Approaching and pressing [E] (or calling interact())
## opens a 3-choice persistent Relic draft via CardDraftOverlay.

signal opened(shrine: RelicShrine3D, player: Player3D)

const INTERACT_RADIUS := 2.4

var is_opened: bool = false
var _elapsed: float = 0.0
var _crystal: MeshInstance3D
var _beam: MeshInstance3D
var _prompt_label: Label3D
var _player_in_range: Player3D = null


static func spawn(parent: Node, world_pos: Vector3) -> RelicShrine3D:
	if parent == null:
		return null
	var shrine := RelicShrine3D.new()
	parent.add_child(shrine)
	shrine.global_position = world_pos
	return shrine


func _ready() -> void:
	add_to_group(&"relic_shrines")
	_build_visuals()


func _process(delta: float) -> void:
	if is_opened:
		return
	_elapsed += delta
	if _crystal:
		_crystal.position.y = 1.15 + sin(_elapsed * 2.8) * 0.12
		_crystal.rotation.y += delta * 1.4

	var player := get_tree().get_first_node_in_group(&"player") as Player3D
	_player_in_range = null
	if player != null and (player.health == null or not player.health.is_dead()):
		var flat := Vector2(player.global_position.x - global_position.x, player.global_position.z - global_position.z)
		if flat.length() <= INTERACT_RADIUS:
			_player_in_range = player

	if _prompt_label:
		_prompt_label.text = "[E] OPEN RELIC SHRINE" if _player_in_range != null else "RELIC SHRINE"
		_prompt_label.modulate = Color(1.0, 0.94, 0.56, 1.0) if _player_in_range != null else Color(0.95, 0.80, 0.40, 0.82)


func _unhandled_input(event: InputEvent) -> void:
	if is_opened or _player_in_range == null or get_tree().paused:
		return
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.physical_keycode == KEY_E:
			interact(_player_in_range)
			get_viewport().set_input_as_handled()


func interact(player: Player3D) -> bool:
	if is_opened or player == null:
		return false
	is_opened = true
	if _crystal:
		_crystal.visible = false
	if _beam:
		_beam.visible = false
	if _prompt_label:
		_prompt_label.visible = false

	var fx_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root
	if fx_parent:
		PulseIndicator3D.spawn(fx_parent, global_position + Vector3(0.0, 1.1, 0.0), Color(3.2, 2.4, 0.8, 1.0), "RELIC!", 1.8)

	opened.emit(self, player)
	return true


func _build_visuals() -> void:
	# Stone plinth base
	var plinth := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.9, 0.72, 0.9)
	plinth.mesh = box
	plinth.position = Vector3(0.0, 0.36, 0.0)
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.24, 0.22, 0.28, 1.0)
	pmat.roughness = 0.85
	plinth.material_override = pmat
	add_child(plinth)

	# Hovering golden relic gem
	_crystal = MeshInstance3D.new()
	var prism := BoxMesh.new()
	prism.size = Vector3(0.36, 0.36, 0.36)
	_crystal.mesh = prism
	_crystal.rotation_degrees = Vector3(35.0, 45.0, 0.0)
	_crystal.position = Vector3(0.0, 1.15, 0.0)
	_crystal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cmat := StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.albedo_color = Color(2.8, 2.1, 0.65, 1.0)
	_crystal.material_override = cmat
	add_child(_crystal)

	# Vertical golden beacon beam so players can spot shrines across the 3D dungeon
	_beam = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.14
	cyl.bottom_radius = 0.32
	cyl.height = 4.5
	_beam.mesh = cyl
	_beam.position = Vector3(0.0, 2.25, 0.0)
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.albedo_color = Color(2.2, 1.7, 0.5, 0.18)
	_beam.material_override = bmat
	add_child(_beam)

	_prompt_label = Label3D.new()
	_prompt_label.text = "RELIC SHRINE"
	_prompt_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt_label.no_depth_test = true
	_prompt_label.font_size = 38
	_prompt_label.outline_size = 12
	_prompt_label.pixel_size = 0.0055
	_prompt_label.modulate = Color(0.98, 0.84, 0.42, 0.9)
	_prompt_label.outline_modulate = Color(0.04, 0.02, 0.06, 1.0)
	_prompt_label.position = Vector3(0.0, 1.95, 0.0)
	add_child(_prompt_label)
