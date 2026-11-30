class_name WavePlanner
extends RefCounted
## Per-run enemy composition for one stage. Each segment is {spawner: {enemy_type: count}}.
## `stage_segments` are the stage's segments: `spawns` ({spawner: count}) and optional `fixed`
## ({enemy_type: count}, placed in the first spawner as part of its count). Other enemies are drawn by
## `weight` from the types unlocked by then; types without a weight appear only where fixed. A spawner in
## `spawners` ({id: {enemies?}}) that lists `enemies` sends only those types.


static func plan(enemies_cfg: Dictionary, stage_segments: Array, rng_seed: int, spawners := {}) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var segments: Array[Dictionary] = []
	for index in stage_segments.size():
		var spawns: Dictionary = stage_segments[index].spawns
		var segment := {}
		var is_first := true
		for spawner in spawns:
			var fixed: Dictionary = stage_segments[index].get("fixed", {}) if is_first else {}
			var allowed: Array = spawners.get(spawner, {}).get("enemies", enemies_cfg.keys())
			var types := {}
			for type in enemies_cfg:
				if type in allowed:
					types[type] = enemies_cfg[type]
			segment[spawner] = _compose(types, int(spawns[spawner]), index, rng, is_first, fixed)
			is_first = false
		segments.append(segment)
	return segments


## One segment's enemies summed over its spawners: {enemy_type: count}.
static func merged(segment: Dictionary) -> Dictionary:
	var total := {}
	for spawner in segment:
		for type in segment[spawner]:
			total[type] = int(total.get(type, 0)) + int(segment[spawner][type])
	return total


## The subset of `enemies_cfg` a stage uses, in the stage's order. The stage's optional `enemy_mix`
## ({type: {unlock?, weight?}}) overrides those keys for this stage.
static func stage_enemies(enemies_cfg: Dictionary, stage: Dictionary) -> Dictionary:
	var mix: Dictionary = stage.get("enemy_mix", {})
	var result := {}
	for type in stage.enemies:
		result[type] = enemies_cfg[type].merged(mix.get(type, {}), true)
	return result


## Spawn times for one segment: enemies come in groups of `group_size` (or a seeded random size up to
## `group_size_max` when that is larger), `group_interval` seconds apart inside a group; group starts are
## spread evenly over `window` (the last group may be smaller). Entries: {time, type, group}.
static func spawn_schedule(composition: Dictionary, window: float, rng: RandomNumberGenerator, group_size := 1, group_interval := 0.0, group_size_max := 0) -> Array[Dictionary]:
	var types: Array = []
	for type in composition:
		for i in int(composition[type]):
			types.append(type)
	var order := Seeded.shuffled(types, rng)
	var smallest := maxi(1, group_size)
	var sizes := _group_sizes(order.size(), smallest, maxi(smallest, group_size_max), rng)
	var gap := window / maxf(1.0, sizes.size())
	var schedule: Array[Dictionary] = []
	for group in sizes.size():
		for member in sizes[group]:
			var i := schedule.size()
			schedule.append({"time": gap * group + group_interval * member, "type": order[i], "group": group})
	return schedule


## Splits `total` enemies into groups of `smallest`..`largest` (random only when the range is open).
static func _group_sizes(total: int, smallest: int, largest: int, rng: RandomNumberGenerator) -> Array[int]:
	var sizes: Array[int] = []
	var left := total
	while left > 0:
		var size := rng.randi_range(smallest, largest) if largest > smallest else smallest
		sizes.append(mini(size, left))
		left -= sizes.back()
	return sizes


## `introduces` puts one of each newly unlocked type in (only the segment's first spawner does);
## `fixed` enemies come first and count toward `total`.
static func _compose(enemies_cfg: Dictionary, total: int, index: int, rng: RandomNumberGenerator, introduces := true, fixed := {}) -> Dictionary:
	var drawn := enemies_cfg.keys().filter(func(k): return float(enemies_cfg[k].get("weight", 0.0)) > 0.0)
	var unlocked := drawn.filter(func(k): return int(enemies_cfg[k].unlock) <= index)
	var fresh := unlocked.filter(func(k): return introduces and int(enemies_cfg[k].unlock) == index and not fixed.has(k))
	var composition := fixed.duplicate()
	for type in fresh:  # newly unlocked types always appear so the preview introduces them
		composition[type] = 1
	var placed: int = composition.values().reduce(func(sum, n): return sum + int(n), 0)
	for n in maxi(0, total - placed):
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
