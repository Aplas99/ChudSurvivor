class_name HitContext
extends RefCounted

## Shared combat event metadata passed across hitboxes, passives, status
## buildup, card triggers, and elemental reactions. Tracks root event identity
## and trigger depth to prevent infinite recursion while keeping player stats
## completely uncapped.

static var _next_event_id: int = 1

var root_event_id: int = 0
var source: Node = null
var source_ability_id: StringName = &"melee"
var delivery: StringName = &"melee"      # melee, orbit, aura, lightning, shard, reaction
var element: StringName = &"physical"    # physical, fire, frost, lightning
var is_heavy_finisher: bool = false
var crit_tiers: int = 0
var trigger_depth: int = 0
var can_lifesteal: bool = true
var status_element: StringName = &""
var status_amount: float = 0.0


static func create(
		attacker: Node,
		ability_id: StringName = &"melee",
		delivery_tag: StringName = &"melee",
		element_tag: StringName = &"physical",
		depth: int = 0,
		parent_event_id: int = 0
) -> HitContext:
	var ctx := HitContext.new()
	if parent_event_id > 0:
		ctx.root_event_id = parent_event_id
	else:
		ctx.root_event_id = _next_event_id
		_next_event_id += 1
	ctx.source = attacker
	ctx.source_ability_id = ability_id
	ctx.delivery = delivery_tag
	ctx.element = element_tag
	ctx.trigger_depth = depth
	ctx.can_lifesteal = (delivery_tag == &"melee")
	return ctx


func create_child(
		ability_id: StringName,
		delivery_tag: StringName,
		element_tag: StringName
) -> HitContext:
	var child := HitContext.create(
		source,
		ability_id,
		delivery_tag,
		element_tag,
		trigger_depth + 1,
		root_event_id
	)
	child.can_lifesteal = false
	return child
