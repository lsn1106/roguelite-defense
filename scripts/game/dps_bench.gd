class_name DpsBench
extends RefCounted
## DPS bench: towers at a fixed level/tech fire at a fixed enemy layout (data/dps_bench.json) and the bench
## measures hp removed per second. Enemies ride their tracks at their type's speed; killed ones are replaced
## in place, so the layout keeps its density. Enemies have their config hp, or never die when `endless`
## (the towers' full output).
## Shared by tools/dps_bench.gd and its tests.

const STEP := 0.05
const WARMUP := 2.0  # seconds before measuring, so missiles in flight are counted fairly
const ENDLESS_HP := 1.0e9  # never depleted, small enough to subtract exactly
const DEFAULT_TYPE := "normal"
const FAR := Vector2(99999, 99999)  # cursor off
const SPREAD_GRID := 6.0  # px between candidate points of a spread layout
const GOLDEN_ANGLE := PI * (3.0 - sqrt(5.0))  # sunflower packing of a blob

static var _spread_cache := {}


static func load_bench(path: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(path)
	var data = JSON.parse_string(text)
	if not data is Dictionary:
		push_error("dps bench: cannot parse %s" % path)
		return {}
	return data


## A tower spec from "kind:tech[:level][@type>type]" (preferred enemy types), at `level` unless it names one.
static func spec(member: String, level: int) -> Dictionary:
	var parts := member.split("@")
	var names := parts[0].split(":")
	var result := {"kind": names[0], "level": int(names[2]) if names.size() > 2 else level, "tech": names[1]}
	if parts.size() > 1:
		result["prefer"] = Array(parts[1].split(">"))
	return result


## A build with one muzzle per `towers` entry ({kind, level, tech?, targeting?, prefer?}).
static func build(cfg: Dictionary, towers: Array) -> Dictionary:
	var result := TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true))
	for spec: Dictionary in towers:
		var tower_def: Dictionary = cfg.slot.towers[spec.kind]
		if tower_def.get("attack", "") == "pull":
			tower_def = tower_def.merged({"floor": float(cfg.orbit.pull_floor)}, true)
		result = TowerBuild.with_tower(result, spec.kind, tower_def, cfg.muzzle)
		var index: int = result.muzzles.size() - 1
		var muzzles: Array = result.muzzles.duplicate()
		muzzles[index] = muzzles[index].merged({"level": int(spec.get("level", 1))}, true)
		result = result.merged({"muzzles": muzzles}, true)
		if str(spec.get("tech", "")) != "":
			result = TowerFusion.with_tech(result, index, spec.tech)
		if spec.has("targeting"):
			result = TowerBuild.with_targeting(result, index, spec.targeting)
		if spec.has("prefer"):
			result = TowerBuild.with_prefer(result, index, spec.prefer)
	return result


## Places `scenario.rows` ({shape, count, type?, …}; enemies default to normal):
## "spread" fills the orbit band `tracks` [min, max] with enemies as far apart as possible;
## "blobs" packs `count` enemies into `blobs` round blobs evenly spaced on `track`.
## Every enemy gets its own track and stands still (blobs could not keep their shape on an elliptic orbit);
## `rng_seed` is unused (layouts are deterministic).
static func layout(cfg: Dictionary, scenario: Dictionary, endless: bool, _rng_seed: int) -> EnemySwarm:
	var orbit := Orbit.new(float(cfg.orbit.a), float(cfg.orbit.b))
	var swarm := EnemySwarm.new(orbit, cfg.orbit, {})
	for row: Dictionary in scenario.rows:
		var type := str(row.get("type", DEFAULT_TYPE))
		var spots: Array = _spread(cfg, row) if row.shape == "spread" else _blobs(cfg, row, float(cfg.enemies[type].radius))
		for spot: Dictionary in spots:
			var enemy := _enemy(cfg, orbit, type, endless)
			enemy.track = spot.track
			enemy.t = spot.t
			enemy.speed = 0.0
			enemy.position = orbit.point_at(enemy.t) * enemy.track
			swarm.add(enemy)
	return swarm


## {track, t} of the point `at` (the point on the base orbit scaled by `track` at parameter `t`).
static func _spot(cfg: Dictionary, at: Vector2) -> Dictionary:
	var x := at.x / float(cfg.orbit.a)
	var y := at.y / float(cfg.orbit.b)
	return {"track": Vector2(x, y).length(), "t": fposmod(atan2(y, x), TAU)}


## `count` points in the band, each the candidate farthest from those already picked (cached per row).
static func _spread(cfg: Dictionary, row: Dictionary) -> Array:
	var key := JSON.stringify([cfg.orbit.a, cfg.orbit.b, row])
	if _spread_cache.has(key):
		return _spread_cache[key]
	var a := float(cfg.orbit.a)
	var b := float(cfg.orbit.b)
	var lo := float(row.tracks[0])
	var hi := float(row.tracks[1])
	var candidates: Array[Vector2] = []
	for gx in range(-int(a / SPREAD_GRID), int(a / SPREAD_GRID) + 1):
		for gy in range(-int(b / SPREAD_GRID), int(b / SPREAD_GRID) + 1):
			var at := Vector2(gx, gy) * SPREAD_GRID
			var scale := Vector2(at.x / a, at.y / b).length()
			if scale >= lo and scale <= hi:
				candidates.append(at)
	var gaps := PackedFloat64Array()
	gaps.resize(candidates.size())
	gaps.fill(INF)
	var picked: Array = []
	var next := 0
	for k in candidates.size():
		if candidates[k].x > candidates[next].x:
			next = k
	for n in int(row.count):
		var chosen := candidates[next]
		picked.append(_spot(cfg, chosen))
		var best := -1.0
		for k in candidates.size():
			gaps[k] = minf(gaps[k], candidates[k].distance_squared_to(chosen))
			if gaps[k] > best:
				best = gaps[k]
				next = k
	_spread_cache[key] = picked
	return picked


## `count` points in `blobs` round blobs (sunflower packing, one `radius` apart) centred on `track`.
static func _blobs(cfg: Dictionary, row: Dictionary, radius: float) -> Array:
	var orbit := Orbit.new(float(cfg.orbit.a), float(cfg.orbit.b))
	var blobs := int(row.blobs)
	var per := int(row.count) / blobs
	var center_track := float(row.track)
	var spots: Array = []
	for k in blobs:
		var center := orbit.point_at(TAU * k / blobs) * center_track
		for i in per:
			var at := center + Vector2.from_angle(i * GOLDEN_ANGLE) * radius * sqrt(i + 0.5)
			spots.append(_spot(cfg, at))
	return spots


## Hp removed per second by `towers` on `scenario` over `seconds` (`endless`: enemies never die).
static func measure(cfg: Dictionary, towers: Array, scenario: Dictionary, endless: bool, seconds: float, rng_seed := 1) -> float:
	var tower_build := build(cfg, towers)
	var swarm := layout(cfg, scenario, endless, rng_seed)
	var system := TowerSystem.new()
	system.orbit = Orbit.new(float(cfg.orbit.a), float(cfg.orbit.b))
	system.rng.seed = rng_seed
	var dealt := 0.0
	var time := 0.0
	while time < WARMUP + seconds:
		swarm.step(STEP)
		var before := _hps(swarm)
		system.update(STEP, tower_build, cfg.towers.gun, swarm, cfg.abilities, func(_e): pass)
		if time >= WARMUP:
			var after := _hps(swarm)
			for i in before.size():
				dealt += before[i] - after[i]
		_replace(cfg, swarm, swarm.take_dead())
		time += STEP
	return dealt / seconds


## Spawn plan of stage `index` as the game spawns it: per segment, one row per spawner
## {spawner, track, count, group: [smallest, largest], enemies: {type: n}}.
static func stage_spawns(cfg: Dictionary, index: int) -> Array:
	var stage: Dictionary = cfg.stages[index]
	var planned := WavePlanner.plan(WavePlanner.stage_enemies(cfg.enemies, stage), stage.segments, stage.spawners)
	return range(planned.size()).map(func(i): return planned[i].keys().map(func(spawner):
		var enemies: Dictionary = planned[i][spawner]
		return {"spawner": spawner, "track": stage.spawners[spawner].track, "count": enemies.values().reduce(func(a, n): return a + int(n), 0),
			"group": WavePlanner.group_range(stage, i, spawner, cfg.get("spawn_group", {})), "enemies": enemies}))


## Spec of each enemy type in stage `index`, in stage order: {name, hp (scaled by the stage), speed, radius,
## appears ("6구간부터" for drawn types, "6·9·10구간" for fixed ones), last (count in the last
## segment), bounty ("골드 5 · 첫 처치 별가루 5", the parts it has, or ""), desc}.
static func stage_enemies(cfg: Dictionary, index: int) -> Array:
	var stage: Dictionary = cfg.stages[index]
	var enemies := WavePlanner.stage_enemies(cfg.enemies, stage)
	var last := WavePlanner.merged(WavePlanner.plan(enemies, stage.segments, stage.spawners).back())
	return enemies.keys().map(func(type):
		var enemy: Dictionary = enemies[type]
		var fixed: Array = range(stage.segments.size()).filter(func(i): return stage.segments[i].get("fixed", {}).has(type))
		var appears := "%d구간부터" % (int(enemy.get("unlock", 0)) + 1) if float(enemy.get("weight", 0.0)) > 0.0 else "·".join(fixed.map(func(i): return str(i + 1))) + "구간"
		var parts: Array = []
		if enemy.get("bounty", {}).has("gold"):
			parts.append("골드 %d" % int(enemy.bounty.gold))
		if enemy.has("first_kill_shards"):
			parts.append("첫 처치 별가루 %d" % int(enemy.first_kill_shards))
		return {"name": enemy.name, "hp": float(enemy.hp) * float(stage.hp_mult), "speed": float(enemy.speed), "radius": float(enemy.radius),
			"appears": appears, "last": int(last.get(type, 0)), "desc": enemy.get("desc", ""),
			"bounty": " · ".join(parts)})


## Replays the last segment of stage `stage_index` through StageRun with `towers` (no slot, cursor off,
## orbit cap `cap`) as the game plays it: the spawn window, then the final sweep (counted from the last
## spawn) until the stage is cleared or times out. Returns the end state {rate: share of the segment's
## spawned hp the towers removed, dps: that hp over the spawn window, left: enemies alive, over: 1 when the
## cap was reached, won: 1 when cleared, time: seconds played}, plus `marks`: the same state at each of
## `marks` seconds into the final sweep (the end state for marks it never reached).
static func measure_stage(cfg: Dictionary, towers: Array, stage_index: int, cap: int, marks := [], rng_seed := 1) -> Dictionary:
	var stages: Array = cfg.stages.map(func(s): return s.merged({"start_towers": []}, true))
	var run_cfg := cfg.merged({"orbit_cap": cap, "stages": stages, "slot": cfg.slot.merged({"start_towers": []}, true)}, true)
	var run := StageRun.new(run_cfg, stage_index, rng_seed)
	var last := run.plan.size() - 1
	run.jump_to_segment(last)
	run.loadout = run.loadout.merged({"build": build(cfg, towers), "tower_ready": not towers.is_empty()}, true)
	var enemies := WavePlanner.stage_enemies(cfg.enemies, run.stage_info())
	var counts := WavePlanner.merged(run.plan[last])
	var spawned := 0.0
	for type in counts:
		spawned += int(counts[type]) * float(enemies[type].hp) * float(run.stage_info().hp_mult)
	var window := WavePlanner.spawn_seconds(run.stage_info(), last)
	var sweep := WavePlanner.clear_seconds(run.stage_info(), last)
	var snaps := {}
	var time := 0.0
	while not run.is_over() and time < window + sweep:
		run.step(STEP, FAR)
		time += STEP
		var swept := sweep - run.sweep_time_left()  # -INF until the last spawn
		for mark in marks:
			if not snaps.has(mark) and swept >= float(mark):
				snaps[mark] = _replay_state(run, spawned, window, time)
	var final := _replay_state(run, spawned, window, time)
	for mark in marks:
		if not snaps.has(mark):
			snaps[mark] = final
	return final.merged({"marks": snaps})


static func _replay_state(run: StageRun, spawned: float, window: float, time: float) -> Dictionary:
	var removed := float(run.towers.damage_by_tower.get(-1, 0.0))  # bench towers carry no id
	return {"rate": removed / spawned if spawned > 0.0 else 1.0, "dps": removed / window, "left": run.swarm.size(),
		"over": 1 if run.end_reason == "overflow" else 0, "won": 1 if run.result == "win" else 0, "time": time}


static func _enemy(cfg: Dictionary, orbit: Orbit, type: String, endless: bool) -> Enemy:
	var enemy := EnemyFactory.create(type, cfg.enemies[type], orbit)
	if endless:
		enemy.max_hp = ENDLESS_HP
		enemy.hp = ENDLESS_HP
	return enemy


## Remaining hp per enemy (dead ones count as 0, so overkill is not counted).
static func _hps(swarm: EnemySwarm) -> PackedFloat64Array:
	var hps := PackedFloat64Array()
	hps.resize(swarm.size())
	for i in swarm.size():
		hps[i] = maxf(0.0, swarm.enemy_at(i).hp)
	return hps


static func _replace(cfg: Dictionary, swarm: EnemySwarm, dead: Array) -> void:
	var orbit := Orbit.new(float(cfg.orbit.a), float(cfg.orbit.b))
	for old: Enemy in dead:
		var enemy := _enemy(cfg, orbit, old.type, false)
		enemy.track = old.track
		enemy.t = old.t
		enemy.lane = old.lane
		enemy.wobble_phase = old.wobble_phase
		enemy.speed = old.speed
		enemy.position = orbit.point_at(enemy.t) * enemy.track
		swarm.add(enemy)
