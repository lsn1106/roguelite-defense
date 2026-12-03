class_name TowerSpecials
extends RefCounted
## Tesla chains, beam lasers (shape in BeamArc) and black holes for TowerSystem (rules in its header). State lives on the system
## (`chains`, `beams`, `beam_focus`, `holes`, `chilled`); hits go through `system.hit` so tallies and effects stay in one place.


## Starts a tesla chain from `first` (just hit for `damage`): it will jump `jumps` times, one jump every
## `hop_seconds`, keeping `decay` of its damage each jump (see update_chains).
static func chain(system: TowerSystem, first: Enemy, damage: float, jumps: int, decay: float, muzzle: Dictionary, abilities_cfg: Dictionary) -> void:
	if jumps <= 0:
		return
	system.chains.append({"from": first.position, "burn_dps": _burn_dps(first), "struck": [first], "damage": damage, "left": jumps, "decay": decay,
		"wait": float(abilities_cfg.chain.hop_seconds), "abilities": muzzle.abilities, "id": int(muzzle.get("id", -1))})


## Lands every chain's jumps that are due: each to the nearest unstruck living enemy within reach of the
## last one hit (see _next_link), keeping its `decay` share of the damage unless it lands on a chilled enemy,
## and passing on a burn.
## A chain ends when it runs out of jumps or of enemies in reach.
static func update_chains(system: TowerSystem, dt: float, swarm: EnemySwarm, abilities_cfg: Dictionary, on_effect: Callable) -> void:
	if system.chains.is_empty():
		return
	var chain_cfg: Dictionary = abilities_cfg.chain
	var hop := float(chain_cfg.hop_seconds)
	var going: Array = []
	for link: Dictionary in system.chains:
		var wait: float = link.wait - dt
		while wait <= 0.0 and int(link.left) > 0:
			link = _jump(system, link, swarm, abilities_cfg, on_effect)
			wait += hop
		if int(link.left) > 0:
			going.append(link.merged({"wait": wait}, true))
	system.chains = going


## `link` one jump on: the next enemy hit and the chain moved to it, or ended (`left` 0) with none in reach.
static func _jump(system: TowerSystem, link: Dictionary, swarm: EnemySwarm, abilities_cfg: Dictionary, on_effect: Callable) -> Dictionary:
	var chain_cfg: Dictionary = abilities_cfg.chain
	var next := _next_link(system, swarm, link.from, link.struck, chain_cfg)
	if next == null:
		return link.merged({"left": 0}, true)
	var damage: float = link.damage * (1.0 if system.is_chilled(next) else float(link.decay))
	if float(link.burn_dps) > 0.0:
		next.apply_poison(float(abilities_cfg.burn.duration), float(link.burn_dps))
	on_effect.call({"kind": "line", "from": link.from, "to": next.position, "color": Color.html(chain_cfg.color), "width": 2.0})
	system.hit(swarm, next, damage, link.abilities, abilities_cfg, on_effect, int(link.id))
	return link.merged({"from": next.position, "burn_dps": _burn_dps(next), "struck": link.struck + [next], "damage": damage, "left": int(link.left) - 1}, true)


static func _burn_dps(enemy: Enemy) -> float:
	return enemy.poison_dps if enemy.is_poisoned() else 0.0


## The nearest living enemy not yet struck within the chain `radius` of `from`; a chilled one counts its
## distance divided by `chill_radius_mult`.
static func _next_link(system: TowerSystem, swarm: EnemySwarm, from: Vector2, struck: Array, chain_cfg: Dictionary) -> Enemy:
	var radius := float(chain_cfg.radius)
	var stretch := float(chain_cfg.chill_radius_mult)
	var best: Enemy = null
	var best_reach := INF
	for enemy: Enemy in swarm.in_circle(from, radius * stretch):
		if enemy.is_dead() or enemy in struck:
			continue
		var reach := from.distance_to(enemy.position) / (stretch if system.is_chilled(enemy) else 1.0)
		if reach <= radius and reach < best_reach:
			best = enemy
			best_reach = reach
	return best


## Turns on this muzzle's beam at `target`, or keeps its beam on with fresh stats (it keeps its own target).
## The beam lasts two intervals from the muzzle's last fire, so it stays on while the muzzle keeps firing.
## A beam starting on the target its muzzle last lit keeps what it built there; a resting muzzle fires none.
## See update_beams.
static func fire_beam(system: TowerSystem, index: int, target: Enemy, muzzle: Dictionary, stats: Dictionary, abilities_cfg: Dictionary) -> void:
	if system.rests.has(index):
		return
	var fresh := {"damage": float(stats.damage), "interval": float(stats.interval), "range": float(stats.range), "abilities": muzzle.abilities,
		"id": int(muzzle.get("id", -1)), "targeting": muzzle.targeting, "prefer": muzzle.prefer, "left": float(stats.interval) * 2.0}
	var at := system.beams.find_custom(func(b): return int(b.source) == index)
	if at >= 0:
		system.beams[at] = system.beams[at].merged(fresh, true)
		return
	var focus: Dictionary = system.beam_focus.get(index, {})
	var stacks := int(focus.stacks) if focus.get("target") == target else 0
	system.beam_focus[index] = {"target": target, "stacks": stacks}
	var arc := BeamArc.start(target.position, abilities_cfg.beam, float(stats.range))
	system.beams.append(fresh.merged({"source": index, "target": target, "carried": stacks, "stacks": stacks, "on": 0.0, "lit": 0.0,
		"clock": 0.0, "arc": arc, "path": arc.path}, true))


## Advances every beam. A beam holds its target while that one lives in range, then takes the muzzle's next
## pick (growing anew, its end there at once) and goes off when there is none. Its `path` is a BeamArc
## from the emitter circling the base to the target, and every `tick` it hits each living enemy within half
## its `width` of it and, while the target is inside a black hole, every enemy inside that hole. It grows by
## `ramp` for every muzzle interval it stays on one target (up to `max_stacks`). Past `active_seconds` on it
## keeps burning the target it is on (switching to none) until that one dies or leaves, then goes off and its
## muzzle rests for `cooldown_seconds` (TowerSystem.rests), losing the charge.
static func update_beams(system: TowerSystem, dt: float, swarm: EnemySwarm, abilities_cfg: Dictionary, on_effect: Callable) -> void:
	if system.beams.is_empty():
		return
	var beam_cfg: Dictionary = abilities_cfg.beam
	var tick := float(beam_cfg.tick)
	var lasting: Array = []
	for beam: Dictionary in system.beams:
		var lit: float = beam.lit + dt
		var target: Enemy = beam.target
		var kept := _in_reach(target, float(beam.range))
		if lit >= float(beam_cfg.active_seconds) and not kept:  # past its on time it only finishes its target
			system.rests[int(beam.source)] = float(beam_cfg.cooldown_seconds)
			system.beam_focus.erase(int(beam.source))
			continue
		var left: float = beam.left - dt
		if not kept:
			target = swarm.pick_target(float(beam.range), beam.targeting, beam.prefer, system.rng)
		if left <= 0.0 or target == null:
			continue
		var arc: Dictionary = beam.arc if kept else BeamArc.retarget(beam.arc, target.position)
		arc = BeamArc.advance(arc, target.position, beam_cfg, float(beam.range), dt)
		var rope: Array = arc.path
		var clock: float = beam.clock + dt
		var on: float = (beam.on if kept else 0.0) + dt
		var carried: int = beam.carried if kept else 0
		var stacks := mini(carried + floori(on / float(beam.interval)), int(beam_cfg.max_stacks))
		var per_tick: float = beam.damage * (1.0 + float(beam_cfg.ramp) * stacks) * tick / float(beam.interval)
		while clock >= tick - 0.000001:
			clock -= tick
			for enemy: Enemy in _on_beam(swarm, rope, float(beam_cfg.width) / 2.0, target, system.holes):
				system.hit(swarm, enemy, per_tick, beam.abilities, abilities_cfg, on_effect, beam.id)
		system.beam_focus[int(beam.source)] = {"target": target, "stacks": stacks}
		lasting.append(beam.merged({"target": target, "carried": carried, "stacks": stacks, "arc": arc, "path": rope, "clock": clock, "on": on, "lit": lit, "left": left}, true))
	system.beams = lasting


## Living enemies inside every black hole `target` is in.
static func _in_holes_with(target: Enemy, holes: Array, swarm: EnemySwarm) -> Array:
	var caught: Array = []
	for hole: Dictionary in holes:
		if target.position.distance_to(hole.center) <= float(hole.radius):
			caught += swarm.in_circle(hole.center, float(hole.radius)).filter(func(e): return not e.is_dead())
	return caught


## Living enemies within `half_width` of the rope `points` and, while `target` is in a black hole, inside it; each once.
static func _on_beam(swarm: EnemySwarm, points: Array, half_width: float, target: Enemy, holes: Array) -> Array:
	var found := {}
	for enemy: Enemy in on_path(swarm, points, half_width) + _in_holes_with(target, holes, swarm):
		found[enemy] = true
	return found.keys()


static func _in_reach(enemy: Enemy, reach: float) -> bool:
	return not enemy.is_dead() and enemy.position.length() <= reach


## Living enemies within `half_width` of the polyline `points`, each once.
static func on_path(swarm: EnemySwarm, points: Array, half_width: float) -> Array:
	var found := {}
	for k in points.size() - 1:
		var from: Vector2 = points[k]
		var span: Vector2 = points[k + 1] - from
		var along := 0.0
		while along <= span.length() + half_width:
			for enemy: Enemy in swarm.in_circle(from + span.normalized() * minf(along, span.length()), half_width):
				if not enemy.is_dead():
					found[enemy] = true
			along += half_width
	return found.keys()


## Living enemies within `half_width` of the segment from the base along `direction` for `length`, each once.
static func on_line(swarm: EnemySwarm, direction: Vector2, length: float, half_width: float) -> Array:
	var found := {}
	var along := half_width
	while along <= length + half_width:
		for enemy: Enemy in swarm.in_circle(direction * minf(along, length), half_width):
			if not enemy.is_dead():
				found[enemy] = true
		along += half_width
	return found.keys()


## Drops a black hole toward the muzzle's target, at most the hole's `range` out, lasting `hole_seconds`;
## waits while this muzzle's last hole is still there.
static func launch_hole(system: TowerSystem, index: int, muzzle: Dictionary, stats: Dictionary, swarm: EnemySwarm, abilities_cfg: Dictionary) -> void:
	if system.holes.any(func(h): return int(h.source) == index):
		return  # one hole at a time per gauss
	var target := swarm.pick_target(INF, muzzle.targeting, muzzle.prefer, system.rng)
	if target == null:
		return
	system.cooldowns[index] = stats.interval
	var hole_cfg: Dictionary = abilities_cfg.hole
	var center := target.position.normalized() * minf(target.position.length(), float(hole_cfg.range))
	system.holes.append({"center": center, "radius": float(hole_cfg.radius), "left": float(stats.hole_seconds), "source": index})


## Holds every living enemy inside `hole` (slowed to `hold_factor`) and spirals it in: it turns around the
## center at `spin_speed` (radians/s) while closing in at `inward_speed` (px/s). The new spot is written back
## as the enemy's orbit angle and scale (`orbit` = the base orbit; without one, enemies are only held).
## Returns the enemies it held.
static func draw_in(hole: Dictionary, swarm: EnemySwarm, hole_cfg: Dictionary, dt: float, hold_seconds: float, orbit: Orbit) -> Array:
	var center: Vector2 = hole.center
	var held: Array = []
	for enemy: Enemy in swarm.in_circle(center, float(hole.radius)):
		if enemy.is_dead():
			continue
		held.append(enemy)
		enemy.apply_slow(hold_seconds, float(hole_cfg.hold_factor))
		if orbit == null or dt <= 0.0:
			continue
		var offset := enemy.position - center
		var closer := maxf(0.0, offset.length() - float(hole_cfg.inward_speed) * dt)
		var spot := center + offset.rotated(float(hole_cfg.spin_speed) * dt).normalized() * closer
		_place(enemy, spot, orbit)
	return held


## Moves `enemy` to `spot` by its orbit angle and scale, keeping its radial lane offset.
static func _place(enemy: Enemy, spot: Vector2, orbit: Orbit) -> void:
	var ride := orbit.point_at(enemy.t).length() * enemy.track
	var lane := enemy.position.length() - enemy.orbit_scale * ride  # lane and wobble, in px
	var at := fposmod(atan2(spot.y / orbit.b, spot.x / orbit.a), TAU)
	var base := orbit.point_at(at).length() * enemy.track
	enemy.t = at
	enemy.orbit_scale = maxf(0.0, (spot.length() - lane) / base)
	enemy.position = spot


## The best living enemy above `floor_scale` by targeting `mode` (random: any, from `rng`), the first type of
## `prefer` present winning; null when every enemy is at the floor.
static func above_floor(swarm: EnemySwarm, floor_scale: float, mode: String, prefer: Array, rng: RandomNumberGenerator) -> Enemy:
	var open: Array = swarm.in_circle(Vector2.ZERO, INF).filter(func(e): return not e.is_dead() and e.orbit_scale > floor_scale)
	for type: String in prefer:
		var preferred := open.filter(func(e): return e.type == type)
		if not preferred.is_empty():
			open = preferred
			break
	if open.is_empty():
		return null
	if mode == "random":
		return open[rng.randi_range(0, open.size() - 1)]
	var best: Enemy = open[0]
	for enemy: Enemy in open:
		if Targeting.score(enemy, mode) > Targeting.score(best, mode):
			best = enemy
	return best
