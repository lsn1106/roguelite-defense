class_name WavePlanner
extends RefCounted
## Enemy composition for one stage, the same every run. Each segment is {spawner: {enemy_type: count}}.
## `stage_segments` are the stage's segments: `spawns` ({spawner: count}) and optional `fixed`
## ({enemy_type: count}, placed in the first spawner as part of its count). The rest of a spawner's count is
## split by `weight` among the types unlocked by then (largest remainder, so counts follow the weights
## exactly); types without a weight appear only where fixed. A spawner in `spawners` ({id: {enemies?}}) that
## lists `enemies` sends only those types. Only the spawn order and timing are random (spawn_schedule).


static func plan(enemies_cfg: Dictionary, stage_segments: Array, spawners := {}) -> Array[Dictionary]:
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
			segment[spawner] = _compose(types, int(spawns[spawner]), index, is_first, fixed)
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


## Seconds segment `index` of `stage` spawns for (`spawn_seconds`).
static func spawn_seconds(stage: Dictionary, index: int) -> float:
	return float(stage.segments[index].spawn_seconds)


## Seconds after the spawns (`clear_seconds`): the rest of the segment, or on the last one the time
## limit to clear the stage.
static func clear_seconds(stage: Dictionary, index: int) -> float:
	return float(stage.segments[index].clear_seconds)


## [smallest, largest] group size of `spawner` in segment `index`: the spawner's own `group`, else the
## segment's, else `spawn_group.size` (1 without it).
static func group_range(stage: Dictionary, index: int, spawner: String, spawn_group: Dictionary) -> Array:
	var default_size := int(spawn_group.get("size", 1))
	var sizes: Array = stage.spawners[spawner].get("group", stage.segments[index].get("group", [default_size, default_size]))
	return [int(sizes[0]), int(sizes[1])]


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
## `fixed` enemies come first and count toward `total`; the rest is split by weight.
static func _compose(enemies_cfg: Dictionary, total: int, index: int, introduces := true, fixed := {}) -> Dictionary:
	var drawn := enemies_cfg.keys().filter(func(k): return float(enemies_cfg[k].get("weight", 0.0)) > 0.0)
	var unlocked := drawn.filter(func(k): return int(enemies_cfg[k].unlock) <= index)
	var fresh := unlocked.filter(func(k): return introduces and int(enemies_cfg[k].unlock) == index and not fixed.has(k))
	var composition := fixed.duplicate()
	for type in fresh:  # newly unlocked types always appear so the preview introduces them
		composition[type] = 1
	var placed: int = composition.values().reduce(func(sum, n): return sum + int(n), 0)
	var shares := _split(unlocked, enemies_cfg, maxi(0, total - placed))
	for type in shares:
		if shares[type] > 0:
			composition[type] = int(composition.get(type, 0)) + shares[type]
	return composition


## `count` split among `types` in proportion to their weights: whole parts first, then one more each to
## the largest remainders (ties: earlier type).
static func _split(types: Array, enemies_cfg: Dictionary, count: int) -> Dictionary:
	if types.is_empty():
		return {}
	var total := 0.0
	for type in types:
		total += float(enemies_cfg[type].weight)
	var result := {}
	var remainders: Array = []
	var left := count
	for i in types.size():
		var exact := count * float(enemies_cfg[types[i]].weight) / total
		result[types[i]] = floori(exact)
		left -= result[types[i]]
		remainders.append({"type": types[i], "rest": exact - floorf(exact), "order": i})
	remainders.sort_custom(func(a, b): return a.rest > b.rest or (a.rest == b.rest and a.order < b.order))
	for k in left:
		result[remainders[k].type] += 1
	return result
