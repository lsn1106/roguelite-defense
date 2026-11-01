class_name WavePlanner
extends RefCounted
## Per-run enemy composition. Each segment is a Dictionary {enemy_type: count}.
## Segment sizes follow the hand-tuned pacing curve `waves.counts`.


static func plan(enemies_cfg: Dictionary, waves_cfg: Dictionary, segment_count: int, rng_seed: int) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var segments: Array[Dictionary] = []
	for index in segment_count:
		segments.append(_compose(enemies_cfg, waves_cfg, index, rng))
	return segments


## Elites appear every `every` segments from `start_segment`; one more every `growth_every` segments.
static func elite_count(index: int, elite_cfg: Dictionary) -> int:
	var since := index - int(elite_cfg.start_segment)
	if since < 0 or since % int(elite_cfg.every) != 0:
		return 0
	return 1 + since / int(elite_cfg.growth_every)


## Evenly spaced spawn events {time, type, elite} over `window` seconds, in shuffled order.
## `elites` random entries are marked elite.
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


static func _compose(enemies_cfg: Dictionary, waves_cfg: Dictionary, index: int, rng: RandomNumberGenerator) -> Dictionary:
	var unlocked := enemies_cfg.keys().filter(func(k): return int(enemies_cfg[k].unlock) <= index)
	var fresh := unlocked.filter(func(k): return int(enemies_cfg[k].unlock) == index)
	var total := int(waves_cfg.counts[index])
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
