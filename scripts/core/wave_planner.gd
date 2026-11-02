class_name WavePlanner
extends RefCounted
## Per-run enemy composition for one stage. Each segment is a Dictionary {enemy_type: count};
## segment sizes come from the stage's `counts`.


static func plan(enemies_cfg: Dictionary, counts: Array, rng_seed: int) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var segments: Array[Dictionary] = []
	for index in counts.size():
		segments.append(_compose(enemies_cfg, int(counts[index]), index, rng))
	return segments


## The subset of `enemies_cfg` a stage uses, in the stage's order.
static func stage_enemies(enemies_cfg: Dictionary, stage: Dictionary) -> Dictionary:
	var result := {}
	for type in stage.enemies:
		result[type] = enemies_cfg[type]
	return result


static func spawn_schedule(composition: Dictionary, window: float, rng: RandomNumberGenerator, elites := 0) -> Array[Dictionary]:
	var types: Array = []
	for type in composition:
		for i in int(composition[type]):
			types.append(type)
	var order := Seeded.shuffled(types, rng)
	var elite_slots := Seeded.shuffled(range(order.size()), rng).slice(0, mini(elites, order.size()))
	var gap := window / maxf(1.0, order.size())
	var schedule: Array[Dictionary] = []
	for i in order.size():
		schedule.append({"time": gap * i, "type": order[i], "elite": i in elite_slots})
	return schedule


static func _compose(enemies_cfg: Dictionary, total: int, index: int, rng: RandomNumberGenerator) -> Dictionary:
	var unlocked := enemies_cfg.keys().filter(func(k): return int(enemies_cfg[k].unlock) <= index)
	var fresh := unlocked.filter(func(k): return int(enemies_cfg[k].unlock) == index)
	var composition := {}
	for type in fresh:  # newly unlocked types always appear so the preview introduces them
		composition[type] = 1
	for n in maxi(0, total - fresh.size()):
		var type := _weighted_pick(unlocked, enemies_cfg, rng)
		composition[type] = int(composition.get(type, 0)) + 1
	return composition


static func _weighted_pick(types: Array, enemies_cfg: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for type in types:
		total += float(enemies_cfg[type].weight)
	var roll := rng.randf() * total
	for type in types:
		roll -= float(enemies_cfg[type].weight)
		if roll <= 0.0:
			return type
	return types.back()
