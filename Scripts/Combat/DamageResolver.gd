extends Node
class_name DamageResolver

enum LOCATION { NOSE, AFT, PORT, STARBOARD }

signal structure_changed(location: String, modules: Array[Module])

@export var hex_rigidbody: HexRigidbody
@export var starting_structure: ArmorConfig

var structure: ArmorConfig
var actor: Actor

@onready var _ship_layout: ShipLayout = self.get_parent()

const location_to_string: Dictionary[LOCATION, String] = {
	LOCATION.NOSE: "nose",
	LOCATION.AFT: "aft",
	LOCATION.PORT: "port",
	LOCATION.STARBOARD: "starboard",
}

const string_to_location: Dictionary[String, LOCATION] = {
	"nose": LOCATION.NOSE,
	"aft": LOCATION.AFT,
	"port": LOCATION.PORT,
	"starboard": LOCATION.STARBOARD,
}

const location_center_offset: Dictionary[LOCATION, int] = {
	LOCATION.NOSE: 0,
	LOCATION.AFT: 180,
	LOCATION.PORT: 90,
	LOCATION.STARBOARD: -90,
}

const location_arc_size: Dictionary[LOCATION, int] = {
	LOCATION.NOSE: 120,
	LOCATION.AFT: 120,
	LOCATION.PORT: 60,
	LOCATION.STARBOARD: 60,
}

func _ready() -> void:
	actor = _ship_layout.get_parent()
	actor.setup_started.connect(_setup)
	actor.damage_taken.connect(_take_damage_from_position)
	hex_rigidbody.collision_occured.connect(_on_collision_occured)

func _setup(config: ActorConfig) -> void:
	starting_structure = config.armor_config
	structure = starting_structure.duplicate()

#Основная логика урона
func _take_damage_from_position(amount: int, from_ax: Vector2i) -> void:
	var location: LOCATION = get_hit_zone(from_ax)
	var location_str: String = location_to_string[location]
	
	var actual_damage: int = min(amount, structure[location_str])
	var excess_damage: int = amount - actual_damage
	structure[location_str] -= actual_damage
	
	GameEvents.log_request.emit("%s took %d damage in %s. Integrity: %d/%d" % [
		actor.display_name, actual_damage, location_str,
		structure[location_str], starting_structure[location_str]
	])
	
	if excess_damage == 0:
		structure_changed.emit(location_str, [] as Array[Module])
		return
	
	var damage_path: Array[Module] = _calculate_damage_path(location)
	for module in damage_path:
		if module == null or !module._active:
			continue
		
		excess_damage = module.take_damage(excess_damage)
		if excess_damage == 0:
			break
	
	structure_changed.emit(location_str, damage_path)

func _calculate_damage_path(location: LOCATION) -> Array[Module]:
	var path: Array[Module] = []
	var grid: Rect2i = _ship_layout.get_grid_rect()
	
	var min_pos: Vector2i = grid.position
	var max_pos: Vector2i = grid.position + grid.size - Vector2i.ONE
	
	var start_pos: Vector2i
	var step: Vector2i
	var step_count: int
	
	match location:
		LOCATION.NOSE:
			start_pos = Vector2i(randi_range(min_pos.x, max_pos.x), max_pos.y)
			step = Vector2i(0, -1)
			step_count = grid.size.y
		LOCATION.AFT:
			start_pos = Vector2i(randi_range(min_pos.x, max_pos.x), min_pos.y)
			step = Vector2i(0, 1)
			step_count = grid.size.y
		LOCATION.STARBOARD:
			start_pos = Vector2i(max_pos.x, randi_range(min_pos.y, max_pos.y))
			step = Vector2i(-1, 0)
			step_count = grid.size.x
		LOCATION.PORT:
			start_pos = Vector2i(min_pos.x, randi_range(min_pos.y, max_pos.y))
			step = Vector2i(1, 0)
			step_count = grid.size.x
		_:
			push_error("DamageResolver: Invalid location for damage path")
			return [] as Array[Module]
	
	for i in step_count:
		var module = _ship_layout.get_module_or_null(start_pos + step * i)
		if module == null or !module._active:
			continue
		path.append(module)
	
	return path

func get_hit_zone(attacker_position: Vector2i) -> LOCATION:
	var to_attacker = attacker_position - hex_rigidbody.axial_position
	var nose_angle = -hex_rigidbody.facing.get_current_angle()
	var port_angle = nose_angle - 90
	var starboard_angle = nose_angle + 90
	
	var attack_direction = AxialUtilities.axial_to_world(to_attacker).normalized()
	var attack_angle = rad_to_deg(attack_direction.angle())
	
	var nose_arc_diff = _angle_difference(nose_angle, attack_angle)
	var port_arc_diff = _angle_difference(port_angle, attack_angle)
	var starboard_arc_diff = _angle_difference(starboard_angle, attack_angle)
	
	if port_arc_diff <= 30 or is_equal_approx(port_arc_diff, 30):
		return LOCATION.PORT
	elif starboard_arc_diff <= 30 or is_equal_approx(starboard_arc_diff, 30):
		return LOCATION.STARBOARD
	elif nose_arc_diff <= 90:
		return LOCATION.NOSE
	else:
		return LOCATION.AFT

func get_location_arc_hexes(location_name: String) -> Array[Vector2i]:
	if !string_to_location.has(location_name):
		push_error("DamageResolver: invalid location name '%s'" % location_name)
		return []
	
	var origin: Vector2i = hex_rigidbody.axial_position
	var radius: int = 5
	var nose_angle: float = hex_rigidbody.facing.get_current_angle()
	
	var location: LOCATION = string_to_location[location_name]
	var arc_center_angle: float = nose_angle + location_center_offset[location]
	var arc_degrees: float = location_arc_size[location]
	
	return AxialUtilities.hexes_in_sector(
		origin, arc_center_angle, arc_degrees, 1, radius
	)

func _angle_difference(angle1: float, angle2: float) -> float:
	var diff = fmod(angle2 - angle1, 360.0)
	diff = _angle_normalize(diff)
	return abs(diff)

func _angle_normalize(angle: float) -> float:
	if angle > 180:
		angle -= 360
	elif angle < -180:
		angle += 360
	return angle

func _on_collision_occured(force: int, direction: Vector2i) -> void:
	GameEvents.log_request.emit("Pushed in the wall, taken %s damage" % force)
	_take_damage_from_position(force, hex_rigidbody.axial_position + direction)
