extends OmniLight3D
class_name BrazierLight
## Warm flickering point light for dungeon braziers and sconces.

@export var base_energy: float = 2.6
@export var flicker_amplitude: float = 0.35
@export var flicker_speed: float = 7.5

var _time_offset: float = 0.0
var _elapsed: float = 0.0


func _ready() -> void:
	_time_offset = fmod(absf(global_position.x * 1.37 + global_position.z * 2.91), 100.0)


func _process(delta: float) -> void:
	_elapsed += delta * flicker_speed
	var t := _elapsed + _time_offset
	var wave := sin(t) * 0.55 + sin(t * 2.31 + 1.4) * 0.30 + sin(t * 4.73) * 0.15
	light_energy = base_energy + wave * flicker_amplitude
