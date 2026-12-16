class_name PassiveLoadoutComponent
extends Node3D

## Manages the player's equipped autonomous passive abilities (default 2 slots:
## e.g. Frost Orbit and Burn Aura).
## Cleanly synchronizes active passive nodes with CardLoadoutComponent so live
## Female/Male character swaps preserve passive levels with zero duplication.

signal passives_changed

const BURN_AURA_SCENE: PackedScene = preload("res://vfx/fire/burn_aura_3d.tscn")

@export var max_slots: int = 2

## Ordered list of equipped passive IDs (up to max_slots).
var equipped_ids: Array[StringName] = []
## Levels keyed by passive ID.
var passive_levels: Dictionary[StringName, int] = {}

var _nodes: Dictionary[StringName, Node3D] = {}
var _player: Player3D


func _ready() -> void:
	_player = get_parent() as Player3D


func has_passive(passive_id: StringName) -> bool:
	return passive_levels.has(passive_id) and int(passive_levels[passive_id]) > 0


func get_passive_level(passive_id: StringName) -> int:
	return int(passive_levels.get(passive_id, 0))


func is_full() -> bool:
	return equipped_ids.size() >= max_slots


## Enforces strict category slots: at most 1 Aura (&"burn_aura") and at most
## 1 Projectile (&"frost_orbit" or &"arcane_volley").
static func get_category(passive_id: StringName) -> StringName:
	match passive_id:
		&"burn_aura":
			return &"aura"
		&"frost_orbit", &"arcane_volley":
			return &"projectile"
	return &"misc"


static func has_category_filled(owned_passives: Dictionary, passive_id: StringName) -> bool:
	if int(owned_passives.get(passive_id, 0)) > 0:
		return false
	var cat := get_category(passive_id)
	if cat == &"misc":
		return false
	for existing_id in owned_passives:
		if int(owned_passives[existing_id]) > 0 and get_category(StringName(existing_id)) == cat:
			return true
	return false


func get_passive_in_category(category: StringName) -> StringName:
	for pid in equipped_ids:
		if get_category(pid) == category:
			return pid
	return &""


func can_accept(passive_id: StringName) -> bool:
	if passive_id.is_empty():
		return false
	if has_passive(passive_id):
		return true
	if is_full():
		return false
	return not has_category_filled(passive_levels, passive_id)


## Rebuilds/updates active passive nodes from an authoritative passive-level map,
## enforcing max 1 Aura + max 1 Projectile.
func sync_from_levels(desired_levels: Dictionary[StringName, int]) -> void:
	if _player == null:
		_player = get_parent() as Player3D

	var next_ids: Array[StringName] = []
	var next_levels: Dictionary[StringName, int] = {}
	var used_categories: Dictionary[StringName, bool] = {}

	# Preserve existing slot order first
	for pid in equipped_ids:
		var lvl := int(desired_levels.get(pid, 0))
		if lvl > 0:
			var cat := get_category(pid)
			if cat != &"misc" and used_categories.has(cat):
				continue
			next_ids.append(pid)
			next_levels[pid] = lvl
			if cat != &"misc":
				used_categories[cat] = true

	# Add any newly unlocked passives up to max_slots & category cap
	for pid: StringName in desired_levels:
		if next_levels.has(pid):
			continue
		var lvl := int(desired_levels[pid])
		if lvl <= 0:
			continue
		var cat := get_category(pid)
		if cat != &"misc" and used_categories.has(cat):
			continue
		if next_ids.size() < max_slots:
			next_ids.append(pid)
			next_levels[pid] = lvl
			if cat != &"misc":
				used_categories[cat] = true

	equipped_ids = next_ids
	passive_levels = next_levels

	# Remove nodes no longer equipped
	var stale: Array[StringName] = []
	for existing_id: StringName in _nodes:
		if not passive_levels.has(existing_id):
			stale.append(existing_id)
	for sid in stale:
		var old_node: Node3D = _nodes[sid]
		if is_instance_valid(old_node):
			old_node.queue_free()
		_nodes.erase(sid)

	# Spawn or reconfigure equipped nodes
	for pid in equipped_ids:
		var lvl := int(passive_levels[pid])
		var node: Node3D = _nodes.get(pid)
		if not is_instance_valid(node):
			node = _instantiate_passive(pid)
			if node == null:
				continue
			add_child(node)
			_nodes[pid] = node
		if node.has_method(&"configure"):
			node.call(&"configure", _player, lvl)

	passives_changed.emit()


func get_active_node(passive_id: StringName) -> Node3D:
	return _nodes.get(passive_id)


func _instantiate_passive(passive_id: StringName) -> Node3D:
	match passive_id:
		&"frost_orbit":
			var fx := FrostOrbit3D.new()
			fx.name = &"FrostOrbit3D"
			return fx
		&"arcane_volley":
			var volley := ArcaneVolley3D.new()
			volley.name = &"ArcaneVolley3D"
			return volley
		&"burn_aura":
			var fx := BURN_AURA_SCENE.instantiate() as BurnAura3D
			fx.name = &"BurnAura3D"
			return fx
	return null
