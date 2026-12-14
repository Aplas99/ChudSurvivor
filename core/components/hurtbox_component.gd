class_name HurtboxComponent
extends Area3D

## Native 3D hurtbox. Hitboxes scan for overlapping HurtboxComponents and offer
## hits via receive_hit():
##   same team    -> REJECTED
##   invulnerable -> REJECTED (emits `evaded` for perfect-dodge checks)
##   guard says so -> BLOCKED / PARRIED (emits `blocked`, no damage)
##   otherwise    -> HIT (emits `hurt` for HealthComponent & hit reactions)

signal hurt(hitbox: HitboxComponent)
signal blocked(hitbox: HitboxComponent, perfect: bool)
signal evaded(hitbox: HitboxComponent)

enum Result { REJECTED, HIT, BLOCKED, PARRIED }

@export var team: HitboxComponent.Team = HitboxComponent.Team.ENEMY
@export var invulnerable: bool = false

## Optional, set by the owner: func(hitbox: HitboxComponent) -> Result.
var guard: Callable


func _ready() -> void:
	monitoring = false
	monitorable = true


func receive_hit(hitbox: HitboxComponent) -> Result:
	if hitbox.team == team and team != HitboxComponent.Team.NEUTRAL:
		return Result.REJECTED
	if invulnerable:
		evaded.emit(hitbox)
		return Result.REJECTED
	if guard.is_valid():
		var result: Result = guard.call(hitbox)
		if result == Result.BLOCKED or result == Result.PARRIED:
			blocked.emit(hitbox, result == Result.PARRIED)
			return result
	hurt.emit(hitbox)
	return Result.HIT
