extends Module
class_name Weapon

@export var weapon_stats: WeaponConfig
var hex_rigidbody: HexRigidbody
var weapon_active: bool = true
var targets: Array[Actor] = []
var _current_target_index: int = 0

#ПУБЛИЧНЫЕ МЕТОДЫ

func setup(new_weapon_stats) -> void:
	weapon_stats = new_weapon_stats
	hex_rigidbody = parent.find_child("HexRigidbody")
	module_name = weapon_stats.config_name
	module_acronym = weapon_stats.config_acronym
	description = weapon_stats.config_description
	_integrity = Integrity.new(weapon_stats.max_weapon_integrity, weapon_stats.max_weapon_integrity)
	TurnManager.phase_started.connect(_on_action_phase_started)

##Стреляет из оружия, если есть возможность
func fire():
	if !_active:
		GameEvents.log_request.emit(weapon_stats.config_name +" is severely damaged. Cannot fire")
		return
	if !weapon_active:
		GameEvents.log_request.emit(weapon_stats.config_name +" is already fired this turn")
		return
	
	if _current_target_index == -1:
		GameEvents.toggle_target.emit(false)
		return
	
	var target: Actor = targets[_current_target_index]
	var target_rigidbody: HexRigidbody = target.find_child("HexRigidbody")
	if !target_rigidbody:
		push_error("%s: target %s has no HexRigidbody" % [
			weapon_stats.config_name, target.display_name
		])
		return
	var hit_chance: float =_calculate_shot(target_rigidbody)
	
	var shots: int = maxi(1, weapon_stats.shots_count)
	var hits: int = 0
	
	for i in shots:
		if randf() <= hit_chance:
			hits += 1
			target.damage_taken.emit(weapon_stats.damage, hex_rigidbody.axial_position)
	var total_damage: int = hits * weapon_stats.damage
	
	GameEvents.log_request.emit(
		"%s fires at %s: %d shot(s), %d hit(s), hit chance: %.0f%%, total damage: %d" % [
			weapon_stats.config_name, target.display_name,
			shots, hits, hit_chance * 100, total_damage
		]
	)
	
	weapon_active = false

func _calculate_shot(target_rigidbody: HexRigidbody) -> float:
	var mods = HitChanceCalculator.Modifiers.new()
	
	mods.accuracy_w = weapon_stats.accuracy
	
	var origin: Vector2i = hex_rigidbody.axial_position
	var target_pos: Vector2i = target_rigidbody.axial_position
	var distance: int = AxialUtilities.distance(origin - target_pos)
	mods.distance_l = abs(distance - weapon_stats.min_range) * 2
	
	var velocity_data: Dictionary[String, Variant] = hex_rigidbody.get_velocity_data()
	var self_velocity: Vector2i = velocity_data["result"]
	var target_velocity: Vector2i = target_rigidbody.get_velocity_data()["result"]
	var relative_velocity: Vector2i = target_velocity - self_velocity
	var r_v_length: int = AxialUtilities.distance(relative_velocity)
	mods.velocity_l = r_v_length * 2
	
	var engines: Array[Module] = ship_layout.get_modules_by_tag(Enums.module_tags.ENGINE)
	var engine: EngineModule
	if engines.size() > 0:
		var module = engines[0]
		if module is EngineModule:
			engine = module
	if engine and !engine.has_spent_thrust:
		mods.inaction_w = 3
	
	return HitChanceCalculator.calculate_hit_chance(mods)

func _get_hit_chance(distance: int) -> float:
	var w_min: float = float(weapon_stats.min_range)
	var w_max: float = float(weapon_stats.max_range)
	var c_near: float = weapon_stats.chance_at_min_range
	var c_far: float = weapon_stats.chance_at_max_range
	
	if is_equal_approx(w_max, w_min):
		return c_far
	
	var pre_t: float = (float(distance) - w_min)/ (w_max - w_min)
	var t: float = clamp(pre_t, 0.0, 1.0)
	
	return lerp(c_near, c_far, t)

func next_target() -> void:
	if targets.is_empty():
		GameEvents.toggle_target.emit(false)
		_current_target_index = -1
		return
	
	var _start_index = _current_target_index
	var _count: int = targets.size()
	
	for i in _count:
		_current_target_index = (_current_target_index + 1) % _count
		if targets[_current_target_index].is_alive():
			GameEvents.target_change.emit(targets[_current_target_index])
			GameEvents.toggle_target.emit(true)
			return
	
	GameEvents.toggle_target.emit(false)
	_current_target_index = -1

##Возвращается доступные действия модуля
func get_available_actions() -> Array[Action]:
	return []

##Возвращает координаты гексов в арке стрельбы
func get_arc_hexes() -> Array[Vector2i]:
	if !hex_rigidbody:
		return []
	var origin = hex_rigidbody.axial_position
	var weapon_facing: HexOrientation = HexOrientation.new()
	weapon_facing.set_direction(weapon_stats.facing_offset+hex_rigidbody.facing.get_current_index())
	return AxialUtilities.hexes_in_sector(origin, weapon_facing.get_current_angle(), 
	weapon_stats.arc_degrees, weapon_stats.min_range, weapon_stats.max_range)

#ПРИВАТНЫЕ МЕТОДЫ

func _on_action_phase_started(phase: Enums.game_states):
	if phase != Enums.game_states.ACTION:
		return
	if !_active:
		return 
	weapon_active = true
	
	targets = find_targets()
	next_target()

func find_targets() -> Array[Actor]:
	if !_active:
		GameEvents.toggle_target.emit(false)
		return []
	
	var alive_actors = TurnManager.alive_actors
	var new_targets: Array[Actor]
	
	for actor in alive_actors:
		if actor == parent:
			continue
		if !actor.has_node("HexRigidbody"):
			continue
		var target_rigidbody: HexRigidbody = actor.find_child("HexRigidbody")
		if !_is_in_arc(target_rigidbody.axial_position):
			continue
		new_targets.append(actor)
	
	return new_targets

func _is_in_arc(target_pos: Vector2i) -> bool:
	var arc_hexes: Array[Vector2i] = get_arc_hexes()
	var result = arc_hexes.has(target_pos)
	return result

func get_stats_text() -> String:
	var stats_text := ""
	for property in weapon_stats.get_property_list():
		if !property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			continue
		if property.type != TYPE_INT and property.type != TYPE_FLOAT:
			continue
		
		stats_text += "%s: %s\n" % [property["name"], weapon_stats.get(property["name"])]
	return stats_text
