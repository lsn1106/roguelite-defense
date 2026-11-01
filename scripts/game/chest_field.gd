class_name ChestField
extends RefCounted
## Chests currently lying outside the orbit.

var chests: Array[Chest] = []


func spawn(at: Vector2, chest_cfg: Dictionary, reward_count: int) -> Chest:
	var chest := Chest.new(at, chest_cfg, reward_count)
	chests.append(chest)
	return chest


## Removes expired chests.
func update(dt: float) -> void:
	var kept: Array[Chest] = []
	for chest in chests:
		chest.life_left -= dt
		if chest.life_left > 0.0:
			kept.append(chest)
	chests = kept


## Damages chests touching the circle; returns and removes the ones that broke.
func hit(center: Vector2, radius: float, damage: float) -> Array[Chest]:
	var broken: Array[Chest] = []
	var kept: Array[Chest] = []
	for chest in chests:
		if chest.position.distance_to(center) <= radius + chest.radius:
			chest.hp -= damage
		if chest.is_broken():
			broken.append(chest)
		else:
			kept.append(chest)
	chests = kept
	return broken
