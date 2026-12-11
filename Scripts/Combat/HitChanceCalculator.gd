extends Node
class_name  HitChanceCalculator

class Modifiers:
	var accuracy_w: int = 10
	var distance_l: int = 0
	var velocity_l: int = 0
	var inaction_w: int = 0
	
	func get_total_w() -> int:
		return accuracy_w + inaction_w
	
	func get_total_l() -> int:
		return distance_l + velocity_l

static func calculate_hit_chance(mods: Modifiers) -> float:
	var w = mods.get_total_w()
	var l = mods.get_total_l()
	var total: float = w + l
	
	if total <= 0:
		return 0.5
	
	var raw_chance = w / total
	
	GameEvents.log_request.emit(
		"Calculating chance \n w total: %d \n l total: %d \n chance: %.0f%%" %[
			w, l, raw_chance * 100
		]
	)
	
	if raw_chance < 0.1:
		return 0.0
	elif raw_chance > 0.9:
		return 1.0
	else:
		return raw_chance
