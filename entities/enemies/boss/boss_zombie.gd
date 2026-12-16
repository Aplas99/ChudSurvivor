class_name BossMonster3D
extends Zombie3D

## Towering Boss Monster extending Zombie3D with:
##  - Massive visual & collision scale (2.25x+ taller than base monsters)
##  - Exponential Boss-tier HP (thousands -> hundreds of thousands -> millions)
##  - High poise / knockback resistance (still staggerable via Perfect Parry)
##  - Visible world-space BossHealthBar3D above its head (+ top-center HUD bar)
##  - Crimson aura light, ShadowVfx3D ground vortex, and huge XP jackpot on death

signal boss_died(boss: BossMonster3D)

const BOSS_ROSTER: Array[Dictionary] = [
	{"name": "GIGACHAD REVENANT", "title": "Lord of the Catacombs"},
	{"name": "THE ALPHA MOGGER", "title": "Warden of Bone"},
	{"name": "COLOSSUS OF COPE", "title": "Eternal Doomer"},
	{"name": "CEO OF BRAINROT", "title": "Abyssal Overlord"},
]

@export_group("Boss Identity & Scale")
@export var boss_name: String = "GIGACHAD REVENANT"
@export var boss_title: String = "Lord of the Catacombs"
@export var boss_scale: float = 2.25
@export var health_bar_height: float = 4.45
@export var aura_color: Color = Color(1.0, 0.22, 0.16, 1.0)

var is_boss: bool = true
var world_health_bar: BossHealthBar3D
var _aura_light: OmniLight3D


func _ready() -> void:
	# Configure boss combat feel before Zombie3D._ready() initializes animation/tint.
	tint_color = Color(0.92, 0.28, 0.24, 1.0)
	knockback_scale = 0.22
	stagger_time = 0.12
	parry_stagger_time = 1.45
	attack_reach = 2.75
	attack_hitbox_offset = Vector3(0.0, 1.45, 1.55)
	attack_hitbox_size = Vector3(2.35, 2.2, 2.3)
	attack_hit_stop = 0.09
	attack_screen_shake = 0.62
	attack_knockback = Vector3(0.0, 1.8, 7.2)
	aggro_range = 24.0
	chase_speed = 2.35
	walk_speed = 1.65

	super._ready()
	add_to_group(&"bosses")

	_apply_boss_scale()
	_attach_boss_visuals()
	_attach_world_health_bar()


func assign_identity(boss_index: int) -> void:
	var entry: Dictionary = BOSS_ROSTER[boss_index % BOSS_ROSTER.size()]
	boss_name = String(entry["name"])
	boss_title = String(entry["title"])
	if is_instance_valid(world_health_bar):
		world_health_bar.configure(health, boss_name)


func _on_died() -> void:
	if is_instance_valid(world_health_bar):
		world_health_bar.visible = false
	if is_instance_valid(_aura_light):
		_aura_light.visible = false
	var fx_parent := get_tree().current_scene if get_tree().current_scene else get_tree().root
	if fx_parent:
		PulseIndicator3D.spawn(
			fx_parent,
			global_position + Vector3(0.0, 2.2, 0.0),
			Color(1.0, 0.82, 0.26, 1.0),
			"BOSS SLAIN!",
			2.2
		)
	boss_died.emit(self)
	super._on_died()


func _apply_boss_scale() -> void:
	if model_pivot:
		model_pivot.scale = Vector3.ONE * boss_scale

	var body_col := get_node_or_null(^"CollisionShape3D") as CollisionShape3D
	if body_col and body_col.shape is CapsuleShape3D:
		var cap := (body_col.shape as CapsuleShape3D).duplicate() as CapsuleShape3D
		cap.radius *= boss_scale * 0.85
		cap.height *= boss_scale
		body_col.shape = cap
		body_col.position.y = cap.height * 0.5

	if hurtbox:
		var h_col := hurtbox.get_node_or_null(^"CollisionShape3D") as CollisionShape3D
		if h_col and h_col.shape is CapsuleShape3D:
			var h_cap := (h_col.shape as CapsuleShape3D).duplicate() as CapsuleShape3D
			h_cap.radius *= boss_scale * 0.92
			h_cap.height *= boss_scale
			h_col.shape = h_cap
			h_col.position.y = h_cap.height * 0.5


func _attach_boss_visuals() -> void:
	_aura_light = OmniLight3D.new()
	_aura_light.name = &"BossAuraLight"
	_aura_light.light_color = aura_color
	_aura_light.light_energy = 2.8
	_aura_light.omni_range = 7.5
	_aura_light.position = Vector3(0.0, 1.8, 0.0)
	_aura_light.shadow_enabled = false
	add_child(_aura_light)

	ShadowVfx3D.attach(self, 2.6, 0.0)


func _attach_world_health_bar() -> void:
	world_health_bar = BossHealthBar3D.new()
	world_health_bar.name = &"BossHealthBar3D"
	world_health_bar.position = Vector3(0.0, health_bar_height, 0.0)
	add_child(world_health_bar)
	world_health_bar.configure(health, boss_name)
