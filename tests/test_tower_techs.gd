extends RefCounted
## Laser, crusher and gauss: their techs (tesla, beam laser, flame, blades, net, black hole) and synergies.

var t: SceneTree
var cfg: Dictionary
var orbit := Orbit.new(300.0, 160.0)
var abilities: Dictionary  # what _fire passes the tower system: cfg.abilities unless a test says otherwise


func run(runner: SceneTree) -> void:
	t = runner
	cfg = t.load_config()
	abilities = cfg.abilities
	_test_tech_lists()
	_test_tesla_chain()
	_test_tesla_numbers()
	_test_tesla_chill()
	_test_tesla_spreads_burn()
	_test_frost_chills()
	_test_beam()
	_test_beam_bends()
	_test_beam_stays_on()
	_test_beam_charge_time()
	_test_beam_rests()
	_test_beam_sweeps()
	_test_beam_curves()
	_test_flame()
	_test_flame_numbers()
	_test_flame_turns()
	_test_flame_rests()
	_test_blades()
	_test_net()
	_test_pull_skips_floored()
	_test_hole()
	_test_one_hole_at_a_time()


## A slot tower of `kind` at `level`, with `tech` picked when given.
func _tower(kind: String, level: int, tech := "") -> Dictionary:
	var build := TowerBuild.with_tower(TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true)), kind, cfg.slot.towers[kind], cfg.muzzle)
	build = build.merged({"muzzles": [build.muzzles[0].merged({"level": level}, true)]}, true)
	return TowerFusion.with_tech(build, 0, tech) if tech != "" else build


func _stats(build: Dictionary) -> Dictionary:
	return TowerBuild.muzzle_stats(build, 0, cfg.towers.gun, cfg.abilities)


func _enemy(position: Vector2, traveled := 0.0, hp := 1000.0) -> Enemy:
	var enemy := EnemyFactory.create("normal", {"hp": hp, "speed": 0.0, "radius": 8.0, "color": "#ffffff"}, orbit)
	enemy.position = position
	enemy.traveled = traveled
	enemy.hp = hp
	return enemy


func _swarm(members: Array) -> EnemySwarm:
	var swarm := EnemySwarm.new(orbit)
	for enemy: Enemy in members:
		swarm.add(enemy)
	return swarm


## The abilities with the beam's emitter held still, so a beam on a standing target keeps one shape.
func _still() -> Dictionary:
	return cfg.abilities.merged({"beam": cfg.abilities.beam.merged({"emitter_seconds": 1e9}, true)}, true)


func _fire(system: TowerSystem, build: Dictionary, swarm: EnemySwarm, dt := 0.0) -> void:
	system.update(dt, build, cfg.towers.gun, swarm, abilities, func(_e): pass)


func _test_tech_lists() -> void:
	var expected := {"laser": ["tesla", "beam"], "crusher": ["flame", "blades"], "gauss": ["net", "hole"]}
	for kind: String in expected:
		var tower: Dictionary = cfg.slot.towers[kind]
		t.check(tower.get("techs", {}).keys() == expected[kind], "%s offers its two techs" % kind)
		t.check(tower.get("growth", []).size() == TowerFusion.max_level(cfg.slot.fusion.xp_levels), "%s grows every level" % kind)
	t.check(_tower("crusher", 3, "blades").muzzles[0].attack == "blades", "a tech can change how the tower attacks")


## Tesla jumps from its target to the nearest enemy within the chain radius, losing `decay` each jump; each
## jump comes `hop_seconds` after the one before.
func _test_tesla_chain() -> void:
	var build := _tower("laser", 3, "tesla")
	var chain: Dictionary = cfg.abilities.chain
	var radius := float(chain.radius)
	var hop := float(chain.hop_seconds)
	var first := _enemy(Vector2(200, 0), 1.0)
	var near := _enemy(Vector2(200 + radius * 0.6, 0))
	var nearer_next := _enemy(Vector2(200 + radius * 1.2, 0))
	var far := _enemy(Vector2(200 + radius * 0.6, radius * 3.0))
	var swarm := _swarm([first, near, nearer_next, far])
	var system := TowerSystem.new()
	_fire(system, build, swarm)
	var dealt := 1000.0 - first.hp
	t.check(dealt > 0.0 and near.hp == 1000.0, "the target is hit at once, the jump not yet")
	_fire(system, build, swarm, hop)
	t.check(is_equal_approx(1000.0 - near.hp, dealt * float(_stats(build).chain_decay)) and nearer_next.hp == 1000.0, "a tick later tesla jumps to the nearest enemy, weaker")
	_fire(system, build, swarm, hop)
	t.check(nearer_next.hp < 1000.0, "and a tick after that to the next")
	_fire(system, build, swarm, hop * 4.0)
	t.check(far.hp == 1000.0, "but not beyond the chain radius")
	t.check(int(_stats(_tower("laser", 3)).chains) == 0, "the plain laser does not jump")


## Tesla jumps 9, 15 and 27 times at levels 3 to 5, losing 10%, 7% and 4% each jump; it hits for about 25 at
## level 5 and fires every 0.8 s at level 3.
func _test_tesla_numbers() -> void:
	var jumps: Array = [3, 4, 5].map(func(level): return int(_stats(_tower("laser", level, "tesla")).chains))
	t.check(jumps == [9, 15, 27], "tesla jumps 9, 15, 27 times (%s)" % [jumps])
	var keeps: Array = [3, 4, 5].map(func(level): return snappedf(float(_stats(_tower("laser", level, "tesla")).chain_decay), 0.001))
	t.check(keeps == [0.9, 0.93, 0.96], "losing 10%%, 7%%, 4%% each jump (%s)" % [keeps])
	var top := float(_stats(_tower("laser", 5, "tesla")).damage)
	t.check(absf(top - 25.0) < 0.5, "level 5 tesla hits for about 25 (%.1f)" % top)
	var stats := _stats(_tower("laser", 3, "tesla"))
	t.check(absf(float(stats.interval) - 0.8) < 0.01, "and fires every 0.8 s (%.2f)" % float(stats.interval))


## Runs the tower system `count` hops on, so pending jumps land without a fresh shot.
func _hops(system: TowerSystem, build: Dictionary, swarm: EnemySwarm, count: int) -> void:
	for k in count:
		_fire(system, build, swarm, float(cfg.abilities.chain.hop_seconds))


## Chilled enemies (hit by frost) take jumps without decay, from farther away; a plain slow does not count.
func _test_tesla_chill() -> void:
	var build := _tower("laser", 3, "tesla")
	var chain: Dictionary = cfg.abilities.chain
	var reach := float(chain.radius) * (1.0 + float(chain.chill_radius_mult)) / 2.0
	var first := _enemy(Vector2(200, 0), 1.0)
	var chilled := _enemy(Vector2(200 + reach, 0))
	var system := TowerSystem.new()
	system.chill(chilled, 5.0)
	var swarm := _swarm([first, chilled])
	_fire(system, build, swarm)
	_hops(system, build, swarm, 1)
	t.check(chilled.hp < 1000.0 and is_equal_approx(1000.0 - chilled.hp, 1000.0 - first.hp), "a chilled enemy farther than the radius takes the jump without decay")
	var head := _enemy(Vector2(200, 0), 1.0)
	var slowed := _enemy(Vector2(200 + reach, 0))
	slowed.apply_slow(5.0, 0.5)
	var plain := TowerSystem.new()
	var others := _swarm([head, slowed])
	_fire(plain, build, others)
	_hops(plain, build, others, 2)
	t.check(slowed.hp == 1000.0, "a merely slowed enemy is not chilled")


func _test_tesla_spreads_burn() -> void:
	var build := _tower("laser", 3, "tesla")
	var first := _enemy(Vector2(200, 0), 1.0)
	var next := _enemy(Vector2(200 + float(cfg.abilities.chain.radius) * 0.5, 0))
	first.apply_poison(5.0, 3.0)
	var system := TowerSystem.new()
	var swarm := _swarm([first, next])
	_fire(system, build, swarm)
	_hops(system, build, swarm, 1)
	t.check(next.is_poisoned(), "a jump from a burning enemy sets the next one burning")


func _test_frost_chills() -> void:
	var build := _tower("slower", 3, "frost")
	var target := _enemy(Vector2(float(_stats(build).range) * 0.5, 0), 1.0)
	var system := TowerSystem.new()
	_fire(system, build, _swarm([target]))
	t.check(system.is_chilled(target), "frost chills what it hits")
	t.check(not system.is_chilled(_enemy(Vector2(10, 0))), "others are not chilled")


## The beam's end is on its target at once and the beam lies from its emitter to it as a rope of points,
## hitting what the rope lies on; it grows while it stays on one target.
func _test_beam() -> void:
	abilities = _still()
	var build := _tower("laser", 3, "beam")
	var stats := _stats(build)
	var beam: Dictionary = cfg.abilities.beam
	var target := _enemy(Vector2(200, 0), 1.0)
	var swarm := _swarm([target])
	var system := TowerSystem.new()
	_fire(system, build, swarm)
	var rope: Array = system.beams[0].path
	t.check(rope.size() > 2 and rope[0].length() <= float(beam.emitter_radius) + 0.01, "the beam is a rope of points from the emitter by the base")
	t.check(rope[-1] == target.position, "ending on its target at once")
	var middle: Vector2 = rope[rope.size() / 2]
	var on_way := _enemy(middle)
	var aside := _enemy(middle + (rope[rope.size() / 2 + 1] - middle).normalized().orthogonal() * 40.0)
	swarm.add(on_way)
	swarm.add(aside)
	_run(system, build, swarm, 0.1)
	t.check(target.hp < 1000.0 and on_way.hp < 1000.0, "hitting the target and what the rope lies on")
	t.check(aside.hp == 1000.0, "but not beside it")
	var early := target.hp
	_run(system, build, swarm, 1.0)
	early -= target.hp
	_run(system, build, swarm, float(stats.interval) * float(beam.max_stacks))
	var late := target.hp
	_run(system, build, swarm, 1.0)
	late -= target.hp
	t.check(late > early * 1.3, "it grows while it stays on the same target")
	system.beams = []
	_fire(system, build, swarm, float(stats.interval))
	t.check(system.beams.size() == 1 and int(system.beams[0].stacks) >= 1, "and a new beam on that target keeps what it built")
	abilities = cfg.abilities


## While the beam's target is inside a black hole, every enemy inside that hole takes the beam's hits too.
func _test_beam_bends() -> void:
	abilities = _still()
	var build := _tower("laser", 3, "beam")
	var hole := {"center": Vector2(200, -40), "radius": 80.0, "left": 10.0, "source": 99}
	var target := _enemy(Vector2(200, 0), 1.0)
	var in_hole := _enemy(Vector2(230, -90))
	var outside := _enemy(Vector2(200, -160))
	var swarm := _swarm([target, in_hole, outside])
	var plain := TowerSystem.new()
	_fire(plain, build, swarm)
	_run(plain, build, swarm, 0.5)
	t.check(target.hp < 1000.0 and in_hole.hp == 1000.0, "(without a hole only the beam hits)")
	for enemy: Enemy in [target, in_hole]:
		enemy.hp = 1000.0
	var system := TowerSystem.new()
	system.holes.append(hole)
	_fire(system, build, swarm)
	_run(system, build, swarm, 0.5)
	t.check(in_hole.hp < 1000.0 and is_equal_approx(1000.0 - in_hole.hp, 1000.0 - target.hp), "with its target in a hole, the beam hits everything in the hole alike")
	t.check(outside.hp == 1000.0, "but nothing outside it")
	var away := TowerSystem.new()
	away.holes.append(hole.merged({"center": Vector2(260, -120)}, true))
	in_hole.hp = 1000.0
	_fire(away, build, swarm)
	_run(away, build, swarm, 0.5)
	t.check(in_hole.hp == 1000.0, "a hole its target is not in does nothing")
	abilities = cfg.abilities


## While it has a target in range the beam never goes off, and it keeps its target until that one is gone.
func _test_beam_stays_on() -> void:
	var build := _tower("laser", 1, "beam")
	var stats := _stats(build)
	var tick := float(cfg.abilities.beam.tick)
	var target := _enemy(Vector2(200, 0), 1.0)
	var swarm := _swarm([target])
	var system := TowerSystem.new()
	_fire(system, build, swarm)
	var always_on := true
	for k in ceili(float(stats.interval) * 4.0 / tick):
		_fire(system, build, swarm, tick)
		always_on = always_on and system.beams.size() == 1
	t.check(always_on, "the beam stays on while its target lives")
	var newcomer := _enemy(Vector2(0, 200), 5.0)
	swarm.add(newcomer)
	_fire(system, build, swarm, float(stats.interval))
	t.check(system.beams[0].target == target, "it keeps its target even when another would be picked first")
	target.hp = 0.0
	newcomer.hp = 0.0
	_fire(system, build, swarm, tick)
	t.check(system.beams.is_empty(), "and goes off once nothing is left in range")


## A level 5 beam laser reaches full charge in three seconds on one target.
func _test_beam_charge_time() -> void:
	var stats := _stats(_tower("laser", 5, "beam"))
	var seconds := float(stats.interval) * float(cfg.abilities.beam.max_stacks)
	t.check(is_equal_approx(seconds, 3.0), "a level 5 beam charges fully in 3 s (%.2f)" % seconds)


## The beam stays on for `active_seconds`; past that it finishes the target it is on (no switching), then goes
## off for `cooldown_seconds` even with targets in range, losing its charge; then it comes back on.
func _test_beam_rests() -> void:
	var build := _tower("laser", 5, "beam")
	var beam: Dictionary = cfg.abilities.beam
	var on := float(beam.active_seconds)
	var rest := float(beam.cooldown_seconds)
	var target := _enemy(Vector2(200, 0), 2.0, 1e9)  # farthest along: picked first
	var other := _enemy(Vector2(0, 200), 1.0, 1e9)
	var swarm := _swarm([target, other])
	var system := TowerSystem.new()
	_fire(system, build, swarm)
	_run(system, build, swarm, on - 0.1)
	t.check(system.beams.size() == 1 and int(system.beams[0].stacks) == int(beam.max_stacks), "the beam stays on, fully charged, for its on time")
	_run(system, build, swarm, 2.0)
	t.check(system.beams.size() == 1 and system.beams[0].target == target, "past it, the beam stays on the target it was on while that one lives")
	target.hp = 0.0
	_run(system, build, swarm, 0.1)
	t.check(system.beams.is_empty(), "and goes off once that target dies, not moving on to another")
	var hp := other.hp
	_run(system, build, swarm, rest - 0.3)
	t.check(system.beams.is_empty() and other.hp == hp, "then rests for its cooldown")
	_run(system, build, swarm, 0.6)
	t.check(system.beams.size() == 1 and int(system.beams[0].stacks) == 0, "then comes back on, charging anew")


## When its target dies the beam ends on the next one at once and grows anew there; as its emitter goes
## round the beam sweeps over the field, hitting what it crosses.
func _test_beam_sweeps() -> void:
	var build := _tower("laser", 3, "beam")
	var first := _enemy(Vector2(200, 0), 2.0)
	var next := _enemy(Vector2(0, 200), 1.0)
	var field: Array = []
	for x in range(40, 280, 40):
		for y in range(40, 280, 40):
			field.append(_enemy(Vector2(x, y)))
	var swarm := _swarm([first, next] + field)
	var system := TowerSystem.new()
	_fire(system, build, swarm)
	_run(system, build, swarm, 1.0)
	t.check(int(system.beams[0].stacks) >= 1, "(it built up on the first target)")
	first.hp = 0.0
	_fire(system, build, swarm, 0.02)
	t.check(system.beams[0].target == next and system.beams[0].path[-1] == next.position, "the end is on the next target at once")
	t.check(int(system.beams[0].stacks) == 0, "and it grows anew on the new target")
	var before := field.filter(func(e): return e.hp < 1000.0).size()
	_run(system, build, swarm, 2.0)
	t.check(field.filter(func(e): return e.hp < 1000.0).size() > before, "sweeping over the field as its emitter goes round")


## A target moving across the beam winds it into wide arcs, S shapes and loops, while it always ends on it.
func _test_beam_curves() -> void:
	var build := _tower("laser", 3, "beam")
	var target := _enemy(Vector2(250, 0), 1.0, 1e9)
	var swarm := _swarm([target])
	var system := TowerSystem.new()
	_fire(system, build, swarm)
	var ends := true
	var swing := 0.0
	var looped := false
	for k in 540:  # nine seconds: within one on time
		target.position = Vector2.from_angle(k * 0.006) * 250.0
		_fire(system, build, swarm, 1.0 / 60.0)
		var path: Array = system.beams[0].path
		ends = ends and path[-1] == target.position
		swing = maxf(swing, _off_line(path, target.position))
		looped = looped or _crosses_itself(path)
	t.check(ends, "the beam always ends on its moving target")
	t.check(swing > 250.0 * 0.3, "it swings far off the line")
	t.check(looped, "and sometimes loops over itself")


## How far the polyline `points` strays from the line through its first point and `target`.
func _off_line(points: Array, target: Vector2) -> float:
	var from: Vector2 = points[0]
	var side := (target - from).normalized().orthogonal()
	var most := 0.0
	for p: Vector2 in points:
		most = maxf(most, absf((p - from).dot(side)))
	return most


## Whether two non-adjacent segments of the polyline `points` cross.
func _crosses_itself(points: Array) -> bool:
	for i in points.size() - 1:
		for j in range(i + 2, points.size() - 1):
			if Geometry2D.segment_intersects_segment(points[i], points[i + 1], points[j], points[j + 1]) != null:
				return true
	return false


## Steps the tower system for `seconds` in small steps.
func _run(system: TowerSystem, build: Dictionary, swarm: EnemySwarm, seconds: float) -> void:
	for k in ceili(seconds / 0.02):
		_fire(system, build, swarm, 0.02)


## Whether the polyline `points` passes within `reach` of `spot`.
func _near(points: Array, spot: Vector2, reach: float) -> bool:
	for k in points.size() - 1:
		if Geometry2D.get_closest_point_to_segment(spot, points[k], points[k + 1]).distance_to(spot) <= reach:
			return true
	return false


func _test_flame() -> void:
	var build := _tower("crusher", 3, "flame")
	var stats := _stats(build)
	var flame: Dictionary = cfg.abilities.flame
	var burn: Dictionary = cfg.abilities.burn
	var reach := float(stats.range)
	var cone := float(stats.cone_deg)
	var tick := float(flame.tick)
	var ahead := _enemy(Vector2(reach * 0.6, 0))
	var beside := _enemy(Vector2(reach * 0.8, 0).rotated(deg_to_rad(cone * 0.4)))
	var behind := _enemy(Vector2(-reach * 0.7, 0))
	var far := _enemy(Vector2(reach * 1.5, 0))
	var swarm := _swarm([ahead, beside, behind, far])
	var system := TowerSystem.new()
	_fire(system, build, swarm)
	t.check(system.flames.size() == 1 and absf(angle_difference(float(system.flames[0].aim), 0.0)) < 0.01, "flame turns on toward its target")
	for k in 3:
		_fire(system, build, swarm, tick)
	var per_tick := float(stats.damage) * tick / float(stats.interval)
	t.check(is_equal_approx(1000.0 - ahead.hp, per_tick * 3.0) and is_equal_approx(1000.0 - beside.hp, per_tick * 3.0), "every tick it hits each enemy in the cone toward its target")
	t.check(behind.hp == 1000.0 and far.hp == 1000.0, "but nothing outside the cone or beyond its reach")
	t.check(ahead.is_poisoned() and is_equal_approx(ahead.poison_dps, float(burn.dps)) and is_equal_approx(ahead.poison_left, float(burn.duration)), "setting what it hits burning (%.0f per second for %.0f s)" % [float(burn.dps), float(burn.duration)])
	t.check(not behind.is_poisoned(), "and only that")


## Flame reaches about 160 with a cone of 60, 105 and 150 degrees at levels 3 to 5.
func _test_flame_numbers() -> void:
	var cones: Array = [3, 4, 5].map(func(level): return float(_stats(_tower("crusher", level, "flame")).cone_deg))
	t.check(cones == [60.0, 105.0, 150.0], "flame cones widen 60, 105, 150 degrees (%s)" % [cones])
	var reach := float(_stats(_tower("crusher", 5, "flame")).range)
	t.check(absf(reach - 160.0) < 2.0, "and reach about 160 (%.0f)" % reach)


## The flame turns toward a new target slowly, `aim_turn` deg/s, hitting only what its cone sweeps over.
func _test_flame_turns() -> void:
	var build := _tower("crusher", 3, "flame")
	var flame: Dictionary = cfg.abilities.flame
	var reach := float(_stats(build).range)
	var turn := deg_to_rad(float(flame.aim_turn))
	var first := _enemy(Vector2(reach * 0.5, 0), 1.0, 1e9)
	var next := _enemy(Vector2(0, reach * 0.5), 2.0)
	var swarm := _swarm([first, next])
	var system := TowerSystem.new()
	_fire(system, build, swarm)
	first.hp = 0.0
	_fire(system, build, swarm, 0.1)
	t.check(system.flames[0].target == next and is_equal_approx(float(system.flames[0].aim), turn * 0.1), "on a new target the flame turns toward it at its turning speed")
	t.check(next.hp == 1000.0, "not reaching it yet")
	var seconds := (PI / 2.0) / turn
	_run(system, build, swarm, seconds + 0.2)
	t.check(is_equal_approx(float(system.flames[0].aim), PI / 2.0) and next.hp < 1000.0, "it gets there in time and burns it")


## Like the beam, flame stays on for `active_seconds`, then rests for `cooldown_seconds` with targets in range.
func _test_flame_rests() -> void:
	var build := _tower("crusher", 3, "flame")
	var flame: Dictionary = cfg.abilities.flame
	var target := _enemy(Vector2(float(_stats(build).range) * 0.5, 0), 1.0, 1e9)
	var swarm := _swarm([target])
	var system := TowerSystem.new()
	_fire(system, build, swarm)
	_run(system, build, swarm, float(flame.active_seconds) - 0.1)
	t.check(system.flames.size() == 1, "flame stays on for its on time")
	_run(system, build, swarm, 0.2)
	t.check(system.flames.is_empty(), "then goes off though its target is still in range")
	var hp := target.hp
	_run(system, build, swarm, float(flame.cooldown_seconds) - 0.3)
	t.check(system.flames.is_empty() and target.hp == hp, "and rests for its cooldown")
	_run(system, build, swarm, 0.6)
	t.check(system.flames.size() == 1, "then comes back on")


## Blades circle the base and cut whatever they touch.
func _test_blades() -> void:
	var build := _tower("crusher", 3, "blades")
	var stats := _stats(build)
	var spin := float(stats.blade_orbit)
	t.check(int(stats.blades) >= 2, "several blades")
	var touched := _enemy(Vector2(spin, 0))
	var between := _enemy(Vector2(spin, 0).rotated(PI / float(stats.blades)))
	var system := TowerSystem.new()
	_fire(system, build, _swarm([touched, between]))
	t.check(touched.hp < 1000.0, "a blade cuts the enemy it touches")
	t.check(between.hp == 1000.0, "the gap between blades does not")
	var still: Dictionary = cfg.abilities.merged({"blades": cfg.abilities.blades.merged({"spin_deg": 0.0}, true)}, true)
	var resting := _enemy(Vector2(spin, 0))
	var held := TowerSystem.new()
	var rest_swarm := _swarm([resting])
	held.update(0.0, build, cfg.towers.gun, rest_swarm, still, func(_e): pass)
	var once := resting.hp
	held.update(1.0, build, cfg.towers.gun, rest_swarm, still, func(_e): pass)
	t.check(once < 1000.0 and resting.hp == once, "a blade cuts an enemy once per pass, not again while still touching it")
	_fire(system, build, _swarm([]), 0.1)
	t.check(system.blade_spots[0].angle() < 0.0, "blades turn against the enemies' travel")


## The net pulls the target and the enemies around it inward together, and stops them for a moment.
func _test_net() -> void:
	var build := _tower("gauss", 3, "net")
	var stats := _stats(build)
	var target := _enemy(Vector2(250, 0), 1.0)
	var caught := _enemy(Vector2(250 + float(stats.net_radius) * 0.5, 0))
	var free := _enemy(Vector2(-250, 0))
	_fire(TowerSystem.new(), build, _swarm([target, caught, free]))
	t.check(target.orbit_scale < 1.0 and is_equal_approx(caught.orbit_scale, target.orbit_scale), "the net pulls its catch inward together")
	t.check(caught.is_slowed() and caught.slow_factor == 0.0, "and stops it for a moment")
	t.check(free.orbit_scale == 1.0 and not free.is_slowed(), "enemies outside the net stay put")


## A gauss passes over enemies already pulled to its floor instead of idling on them.
func _test_pull_skips_floored() -> void:
	var build := _tower("gauss", 1)
	var floor_scale := 0.25
	build = build.merged({"muzzles": [build.muzzles[0].merged({"floor": floor_scale}, true)]}, true)
	var leader := _enemy(Vector2(100, 0), 10.0)
	leader.orbit_scale = floor_scale
	var next := _enemy(Vector2(-250, 0), 1.0)
	_fire(TowerSystem.new(), build, _swarm([leader, next]))
	t.check(next.orbit_scale < 1.0, "the gauss pulls the next enemy when the leader is already at its floor")


## The black hole flies toward the target, stops (at most its range out) and spirals the enemies around it
## slowly in toward its center.
func _test_hole() -> void:
	var build := _tower("gauss", 3, "hole")
	var hole: Dictionary = cfg.abilities.hole
	var swarm := EnemySwarm.new(orbit, {"return_speed": 0.0, "wobble": 0.0, "wobble_speed": 0.0})
	var target := _on_orbit(0.0, 1.0)
	var nearby := _on_orbit(0.15)
	nearby.orbit_scale = 0.85  # rides a little inside, so the hole moves it off its orbit
	nearby.position *= 0.85
	var far := _on_orbit(PI)
	for enemy: Enemy in [target, nearby, far]:
		swarm.add(enemy)
	var system := TowerSystem.new()
	system.orbit = orbit
	_fire(system, build, swarm)
	var center: Vector2 = system.holes[0].center
	t.check(system.holes.size() == 1 and center.is_equal_approx(target.position.normalized() * minf(target.position.length(), float(hole.range))), "the hole stops at the target, at most its range out")
	var start := nearby.position - center
	for i in 5:
		swarm.step(0.1)
		_fire(system, build, swarm, 0.1)
	swarm.step(0.0)
	var now := nearby.position - center
	t.check(nearby.is_slowed(), "it holds the enemies around it")
	t.check(now.length() < start.length() and now.length() > start.length() - float(hole.inward_speed) * 0.5 - 1.0, "and draws them in slowly")
	t.check(absf(angle_difference(start.angle(), now.angle())) > float(hole.spin_speed) * 0.5 * 0.5, "spinning them around its center")
	t.check(far.orbit_scale == 1.0 and not far.is_slowed(), "enemies outside it stay put")
	for i in int(float(system.holes[0].left) / 0.1) + 1:
		swarm.step(0.1)
		_fire(system, build, swarm, 0.1)
	var drawn := nearby.orbit_scale
	t.check(system.holes.is_empty() and absf(drawn - 0.85) > 0.05, "the hole moved its catch off its orbit")
	var idle := TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true))  # no new hole meanwhile
	for i in 100:
		swarm.step(0.1)
		_fire(system, idle, swarm, 0.1)
	t.check(is_equal_approx(nearby.orbit_scale, 0.85), "once the hole is gone the catch goes back to the orbit it rode before")


## A gauss never drops a second black hole while its last one is still there.
func _test_one_hole_at_a_time() -> void:
	var build := _tower("gauss", 5, "hole")
	var stats := _stats(build)
	t.check(float(stats.interval) < float(stats.hole_seconds), "(at this level the interval is shorter than the hole)")
	var system := TowerSystem.new()
	var swarm := _swarm([_enemy(Vector2(200, 0), 1.0)])
	_fire(system, build, swarm)
	_fire(system, build, swarm, float(stats.interval) + 0.01)
	t.check(system.holes.size() == 1, "no second hole before the first one ends")
	_fire(system, build, swarm, float(stats.hole_seconds))
	_fire(system, build, swarm, 0.01)
	t.check(system.holes.size() == 1 and float(system.holes[0].left) > float(stats.hole_seconds) - 0.1, "the next one comes once it has ended")


## An enemy riding its orbit at angle `t` (orbit scale 1, track 1).
func _on_orbit(at: float, traveled := 0.0) -> Enemy:
	var enemy := _enemy(orbit.point_at(at), traveled)
	enemy.t = at
	return enemy
