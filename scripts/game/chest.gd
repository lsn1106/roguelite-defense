class_name Chest
extends RefCounted
## Treasure chest dropped by an elite. Only player attacks damage it; it vanishes after its lifetime.

var position: Vector2
var radius: float
var max_hp: float
var hp: float
var lifetime: float
var life_left: float
var reward_count: int


func _init(at: Vector2, chest_cfg: Dictionary, cards: int) -> void:
	position = at
	radius = float(chest_cfg.radius)
	max_hp = float(chest_cfg.hp)
	hp = max_hp
	lifetime = float(chest_cfg.lifetime)
	life_left = lifetime
	reward_count = cards


func is_broken() -> bool:
	return hp <= 0.0
