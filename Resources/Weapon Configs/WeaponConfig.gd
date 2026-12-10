extends Resource
class_name WeaponConfig

@export var max_weapon_integrity: int = 8
@export var config_name: String = "Weapon"
@export var config_acronym: String = "W0"
@export var config_description: String = "(No description provided)"
@export var damage: int = 5
@export var shots_count: int = 2
@export var max_range: int = 6
@export var min_range: int = 3
@export var chance_at_max_range: float = 0.5
@export var chance_at_min_range: float = 1.0
@export var arc_degrees: int = 120
@export var facing_offset: int = 1 #поворотов на 60 градусов по часовой
