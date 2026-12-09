extends Node2D
class_name HexRigidbody

@export var actor_mediator: ActorMediator


#Текущая скорость тела, применяется в конце хода
var _velocity = Vector2i.ZERO
#Смещение тела с учетом скорости и обьектов на пути
var _displacement = Vector2i.ZERO
#Скорость с прошлого хода
var _previous_velocity = Vector2i.ZERO
#Одноразовые изменения скорости
var _impulse_dict: Dictionary[String, Vector2i] = {}
#Постоянные силы действующие на тело
var _force_dict: Dictionary[String, Vector2i] = {}

var _hex_rigidbody_state: Dictionary[String, Variant]

#текущее положение обьекта на игровой сетке
var axial_position = Vector2i.ZERO:
	set(value):
		axial_position = value
		parent.position = AxialUtilities.axial_to_world(axial_position)
	get():
		return axial_position
#текущая ориентация обьекта
var facing = HexOrientation.new():
	set(value):
		facing.set_direction(value)
		facing_changed.emit(facing)
	get():
		return facing

func _save_state() -> Dictionary[String, Variant]:
	return {
		"facing": facing.get_current_name(),
		"axial_position": axial_position,
		"_velocity": _velocity,
		"_displacement": _displacement,
		"_previous_velocity": _previous_velocity,
		"_impulse_dict": _impulse_dict.duplicate(),
		"_force_dict": _force_dict.duplicate()
	}

func restore_initial_state():
	var state = _hex_rigidbody_state
	facing = state["facing"]
	axial_position = state["axial_position"]
	_previous_velocity = state["_previous_velocity"]
	_impulse_dict = state["_impulse_dict"].duplicate()
	_force_dict = state["_force_dict"].duplicate()
	
	_velocity = _calculate_velocity()
	_displacement = _calculate_displacement()
	velocity_changed.emit(get_velocity_data())

@onready var parent: Actor = self.get_parent()
@onready var event_bus: Node

signal facing_changed(facing: HexOrientation)
signal velocity_changed(velocity_data: Dictionary[String, Variant])
signal collision_occured(force: int, collision_facing: Vector2i)

#ПУБЛИЧНЫЕ МЕТОДЫ

func get_velocity_data() -> Dictionary[String, Variant]:
	return {
		"previous_velocity": _previous_velocity,
		"impulse_dict": _impulse_dict.duplicate(),
		"force_dict": _force_dict.duplicate(),
		"result": _calculate_velocity(),
	}

func add_force(force_name: String, value: Vector2i):
	_register_impact(_force_dict, force_name)
	_force_dict[force_name] += value
	velocity_changed.emit(get_velocity_data())

func add_impulse(impulse_name: String, value: Vector2i):
	_register_impact(_impulse_dict, impulse_name)
	_impulse_dict[impulse_name] += value
	velocity_changed.emit(get_velocity_data())

#ЛОКАЛЬНЫЕ МЕТОДЫ

func _ready() -> void:
	actor_mediator.physics_finished.connect(_on_physics_finished)
	parent.turn_started.connect(_physics_turn_started)
	if parent.has_signal("setup_started"):
		parent.setup_started.connect(_on_setup)
	if parent.has_signal("turn_started"):
		parent.turn_started.connect(_on_turn_start)

##Фаза инициализации корабля
func _on_setup(_config: ActorConfig):
	axial_position = _config.spawn_point
	facing = _config.initial_facing

##Фаза планирования движения
func _on_turn_start(_actor: Actor, _phase: Enums.game_states):
	if _phase != Enums.game_states.MOVEMENT:
		return
	_displacement = _calculate_displacement()
	_velocity = _calculate_velocity()
	velocity_changed.emit(get_velocity_data())
	_hex_rigidbody_state = _save_state()

##Конец фазы движения, фактическое перемещение
func _on_physics_finished():
	_apply_velocity()
	_commit_velocity()
	velocity_changed.emit(get_velocity_data())
	
	TurnManager.notify_physics_completed()

#ВСПОМОГАТЕЛЬНЫЕ МЕТОДЫ

func _calculate_velocity() -> Vector2i:
	var new_velocity = _previous_velocity
	for impulse in _impulse_dict.values():
		new_velocity += impulse
	for force in _force_dict.values():
		new_velocity += force
	return new_velocity

func _calculate_displacement() -> Array[Vector2i]:
	var th_velocity = _calculate_velocity()
	var path = decompose_path(th_velocity, facing.get_current_vector())
	var displacement = Vector2i.ZERO
	var last_link = Vector2i.ZERO
	for link in path:
		var predicted_position = axial_position + displacement + link
		var clamped_position = AxialUtilities.axial_clamp(predicted_position, HexGridClass.get_grid_radius())
		if clamped_position != predicted_position:
			last_link = link
			break
		displacement += link
	return [displacement, last_link]

func _commit_velocity():
	_previous_velocity = _velocity
	_impulse_dict.clear()

func _register_impact(dict: Dictionary[String, Vector2i], force_name: String):
	if !dict.has(force_name):
		dict[force_name] = Vector2i.ZERO

func _apply_velocity():
	var d_l_array: Array[Vector2i] = _calculate_displacement()
	_displacement = d_l_array[0]
	var last_link = d_l_array[1]
	var wasted_impulse: int = AxialUtilities.distance(_velocity - _displacement)
	if _displacement != _velocity:
		_velocity = - _displacement #Отражение траектории при столкновении
		collision_occured.emit(wasted_impulse, last_link)
	axial_position = axial_position + _displacement

##Начало фазы физики
func _physics_turn_started(_actor: Actor, phase: Enums.game_states):
	if phase != Enums.game_states.PHYSICS:
		return
	_velocity = _calculate_velocity()
	actor_mediator.call_physics_started(_velocity)

func decompose_path(path: Vector2i, main_dir: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var dirs = AxialUtilities.get_directions_table()
	
	if path == Vector2i.ZERO:
		return out
	
	for i in range(6):
		var da: Vector2i = dirs[i]["vector"]
		var db: Vector2i = dirs[(i+1)%6]["vector"]
		
		var det: int = da.x * db.y - db.x * da.y # +- 1
		var a: int = (path.x * db.y - path.y * db.x) * det
		var b: int = (path.y * da.x - path.x * da.y) * det
		
		if a < 0 or b < 0:
			continue
		
		if a == 0:
			out.resize(b)
			out.fill(db)
			return out
		elif b == 0:
			out.resize(a)
			out.fill(da)
			return out
		
		var ang_a: float = abs(AxialUtilities.angle_between(main_dir, da))
		var ang_b: float = abs(AxialUtilities.angle_between(main_dir, db))
		var outb: Array[Vector2i] = []
		
		out.resize(a)
		out.fill(da)
		outb.resize(b)
		outb.fill(db)
		if ang_a < ang_b:
			out.append_array(outb)
			return out
		else:
			outb.append_array(out)
			return outb
	
	push_error("decompose_path: decomposition not found")
	return []
