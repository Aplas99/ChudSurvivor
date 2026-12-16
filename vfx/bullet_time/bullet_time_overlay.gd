class_name BulletTimeOverlay
extends CanvasLayer

## Full-screen visual feedback for true Bullet Time (Perfect Dodge slow-mo).
## Owned by HitFeedbackService; animates an expanding time-warp ripple ring on
## entry and a cool cyan-indigo edge vignette while enemies are slowed.

const SHADER: Shader = preload("res://vfx/bullet_time/bullet_time.gdshader")

var _rect: ColorRect
var _mat: ShaderMaterial
var _active: bool = false
var _strength: float = 0.0
var _warp_progress: float = 1.0


func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.visible = false
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_rect.material = _mat
	add_child(_rect)


func trigger_enter() -> void:
	_active = true
	_warp_progress = 0.0
	if _rect:
		_rect.visible = true
	_sync_shader()


func trigger_exit() -> void:
	_active = false


func _process(delta: float) -> void:
	var target := 1.0 if _active else 0.0
	var speed := 11.0 if _active else 5.5
	_strength = move_toward(_strength, target, delta * speed)
	if _warp_progress < 1.0:
		_warp_progress = minf(_warp_progress + delta / 0.36, 1.0)

	if _rect:
		_rect.visible = _strength > 0.005 or _warp_progress < 0.99
		if _rect.visible:
			_sync_shader()


func _sync_shader() -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter(&"strength", _strength)
	_mat.set_shader_parameter(&"warp_progress", _warp_progress)
