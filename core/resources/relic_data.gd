class_name RelicData
extends Resource

## Data schema for Megabonk/RoR2-style persistent Dungeon Relics found inside
## 3D Relic Shrines/Chests (separate from level-up cards).

@export var id: StringName = &""
@export var title: String = "Ancient Relic"
@export_multiline var description: String = ""
@export var accent_color: Color = Color(0.96, 0.78, 0.28, 1.0)

## Special passive rule ID evaluated by RelicLoadoutComponent
## (e.g. &"offensive_defense", &"parry_capacitor", &"momentum_boots",
##  &"boss_slayer", &"magnet_charm", &"glass_prism").
@export var effect_id: StringName = &""

@export_group("Optional Flat Modifiers")
@export var bonus_projectiles: int = 0
@export var bonus_lightning_bounces: int = 0
@export var max_health_percent_delta: float = 0.0
@export var xp_magnet_radius_bonus: float = 0.0
@export var powerup_duration_percent: float = 0.0
