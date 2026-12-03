class_name TowerFlame
extends RefCounted
## Flame throwers for TowerSystem. A muzzle's flame stays on while it has a target in range: a cone of
## its level's `cone_deg` out to the muzzle's range that turns toward its target at `aim_turn` deg/s, hitting every living
## enemy inside it each `tick` for damage x tick / interval (the muzzle's damage per interval, spread over its
## ticks). It keeps its target while that one lives in range, then takes the muzzle's next pick. After
## `active_seconds` on it goes off and its muzzle rests for `cooldown_seconds` (TowerSystem.rests). State lives
## on the system (`flames`).


## Turns on this muzzle's flame at `target`, or keeps it on with fresh stats; a resting muzzle fires none.
## The flame lasts two intervals from the muzzle's last fire, so it stays on while the muzzle keeps firing.
static func fire(system: TowerSystem, index: int, target: Enemy, muzzle: Dictionary, stats: Dictionary) -> void:
	if system.rests.has(index):
		return
	var fresh := {"damage": float(stats.damage), "interval": float(stats.interval), "range": float(stats.range), "cone": float(stats.cone_deg), "abilities": muzzle.abilities,
		"id": int(muzzle.get("id", -1)), "targeting": muzzle.targeting, "prefer": muzzle.prefer, "left": float(stats.interval) * 2.0}
	var at := system.flames.find_custom(func(f): return int(f.source) == index)
	if at >= 0:
		system.flames[at] = system.flames[at].merged(fresh, true)
		return
	system.flames.append(fresh.merged({"source": index, "target": target, "aim": target.position.angle(), "lit": 0.0, "clock": 0.0}, true))


## Advances every flame: turns it toward its target and hits the cone each tick; one on for `active_seconds` goes off
## and rests its muzzle.
static func update(system: TowerSystem, dt: float, swarm: EnemySwarm, abilities_cfg: Dictionary, on_effect: Callable) -> void:
	if system.flames.is_empty():
		return
	var flame_cfg: Dictionary = abilities_cfg.flame
	var tick := float(flame_cfg.tick)
	var lasting: Array = []
	for flame: Dictionary in system.flames:
		var lit: float = flame.lit + dt
		if lit >= float(flame_cfg.active_seconds):
			system.rests[int(flame.source)] = float(flame_cfg.cooldown_seconds)
			continue
		var target: Enemy = flame.target
		if target.is_dead() or target.position.length() > float(flame.range):
			target = swarm.pick_target(float(flame.range), flame.targeting, flame.prefer, system.rng)
		var left: float = flame.left - dt
		if left <= 0.0 or target == null:
			continue
		var turn := deg_to_rad(float(flame_cfg.aim_turn)) * dt
		var aim: float = flame.aim + clampf(angle_difference(flame.aim, target.position.angle()), -turn, turn)
		var clock: float = flame.clock + dt
		var per_tick: float = flame.damage * tick / float(flame.interval)
		while clock >= tick - 0.000001:
			clock -= tick
			for enemy: Enemy in in_cone(swarm, aim, float(flame.range), float(flame.cone)):
				system.hit(swarm, enemy, per_tick, flame.abilities, abilities_cfg, on_effect, int(flame.id))
		lasting.append(flame.merged({"target": target, "aim": aim, "lit": lit, "left": left, "clock": clock}, true))
	system.flames = lasting


## Living enemies within `reach` of the base whose direction is within half of `cone_deg` of `aim`.
static func in_cone(swarm: EnemySwarm, aim: float, reach: float, cone_deg: float) -> Array:
	var half := deg_to_rad(cone_deg) / 2.0
	return swarm.in_circle(Vector2.ZERO, reach).filter(func(e): return not e.is_dead() and absf(angle_difference(aim, e.position.angle())) <= half)
