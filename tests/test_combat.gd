extends RefCounted
## Enemies, the enemy swarm (queries, targeting, pulses), hit effects, projectiles.

const ABILITIES := {
	"splash": {"radius": 45.0, "ratio": 0.5},
	"slow": {"duration": 1.0, "factor": 0.5},
	"poison": {"duration": 2.0, "dps_ratio": 0.5},
	"homing": {"speed": 100.0},
	"laser": {"damage_mult": 0.5, "color": "#ff60c0"},
}
const TOWER := {"range": 200.0, "damage": 10.0, "interval": 0.5, "bullet_speed": 100.0, "aim_lead": 0.0, "color": "#40b0a0"}

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	_test_native_core()
	_test_enemy_regen()
	_test_orbit_return()
	_test_jitter()
	_test_heal_pulse()
	_test_enemy_grid()
	_test_swarm_lifecycle()
	_test_targeting_basics()
	_test_targeting_modes()
	_test_targeting_prefer_type()
	_test_hit_plain_and_splash()
	_test_slow()
	_test_poison()
	_test_projectile()
	_test_bullet()
	_test_aim_lead()
	_test_buckshot()
	_test_gun_jitter()
	_test_tractor()
	_test_cluster_radius()
	_test_tower_tally()
	_test_sticky()
	_test_frost()
	_test_orbit_ride()
	_test_tower_delivery()
	_test_elite_enemy()


## Enemies live as plain data in the native SwarmCore (native/, GDExtension); an Enemy is a handle to
## one of them, detached with a copy of its data once it leaves the swarm.
func _test_native_core() -> void:
	t.check(ClassDB.class_exists("Enemy") and ClassDB.class_exists("SwarmCore"), "native enemy classes are loaded (build native/ first)")
	var orbit := Orbit.new(300.0, 160.0)
	var a := _enemy(orbit, Vector2(300, 0), 5.0)
	var b := _enemy(orbit, Vector2(-300, 0), 9.0)
	var swarm := _swarm([a, b])
	t.check(swarm is SwarmCore and swarm.enemy_at(1) == b, "the swarm hands out the same handle for the same enemy")
	swarm.step(0.1)
	t.check(b.traveled == 9.0 and b.position != Vector2(-300, 0), "handles read the swarm's live data")
	b.hp = 0.0
	var dead := swarm.take_dead()
	t.check(dead == [b] and swarm.size() == 1 and swarm.enemy_at(0) == a, "take_dead returns the handles it removed")
	swarm.step(0.1)
	t.check(b.is_dead() and b.traveled == 9.0, "a removed enemy keeps its last data")
	var other := _swarm([a])
	other.step(0.1)
	t.check(swarm.enemy_at(0) != a and other.enemy_at(0) == a, "adding to another swarm moves the handle; the old swarm makes a new one")


## One movement step from raw config (config.orbit as `motion_cfg`, config.regen as `regen_cfg`).
func _step(enemy: Enemy, dt: float, orbit: Orbit, regen_cfg: Dictionary, motion_cfg := {}) -> bool:
	return enemy.advance(dt, orbit, EnemyMotion.from_config(motion_cfg, regen_cfg))


func _enemy(orbit: Orbit, position := Vector2.ZERO, traveled := 0.0, hp := 100.0, is_regen := false, speed := 0.0) -> Enemy:
	var cfg := {"hp": 100.0, "speed": speed, "radius": 8.0, "color": "#ffffff", "regen": is_regen}
	var enemy := EnemyFactory.create("normal", cfg, orbit)
	if position != Vector2.ZERO:
		enemy.position = position
	enemy.traveled = traveled
	enemy.hp = hp
	return enemy


func _swarm(members: Array) -> EnemySwarm:
	var swarm := EnemySwarm.new(Orbit.new(300.0, 160.0))
	for enemy: Enemy in members:
		swarm.add(enemy)
	return swarm


func _brute_in_circle(enemies: Array[Enemy], center: Vector2, radius: float) -> Array[Enemy]:
	var hits: Array[Enemy] = []
	for enemy in enemies:
		if enemy.position.distance_to(center) <= radius + enemy.radius:
			hits.append(enemy)
	return hits


func _test_swarm_lifecycle() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var regen_cfg := {"cooldown": 0.5, "radius": 500.0, "ratio": 0.5}
	var swarm := EnemySwarm.new(orbit, {}, regen_cfg)
	var healer := _enemy(orbit, Vector2.ZERO, 0.0, 100.0, true)
	var hurt := _enemy(orbit, Vector2.ZERO, 0.0, 20.0)
	swarm.add(healer)
	swarm.add(hurt)
	t.check(swarm.size() == 2 and not swarm.in_circle(hurt.position, 1.0).is_empty(), "added enemies are queryable right away")
	var pulses: Array[Vector2] = []
	for i in 6:
		pulses.append_array(swarm.step(0.1))
	t.check(pulses.size() == 1 and swarm.heal_pulses == 1, "step reports regen pulses")
	t.check(is_equal_approx(hurt.hp, 70.0), "pulse heals nearby enemies by ratio of max hp")
	hurt.take_damage(1000.0)
	var dead := swarm.take_dead()
	t.check(dead.size() == 1 and dead[0] == hurt and swarm.size() == 1, "take_dead removes and returns the dead")
	t.check(swarm.take_dead().is_empty(), "nothing dead -> nothing removed")
	t.check(swarm.in_circle(hurt.position, 1.0).filter(func(e): return e == hurt).is_empty(), "removed enemies leave the index")


func _test_enemy_regen() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var regen_cfg := {"cooldown": 2.0, "radius": 80.0, "ratio": 0.3}
	var enemy := _enemy(orbit, Vector2.ZERO, 0.0, 100.0, true)
	t.check(not _step(enemy, 1.5, orbit, regen_cfg), "no heal pulse before cooldown")
	enemy.take_damage(10.0)
	t.check(not _step(enemy, 1.5, orbit, regen_cfg), "hit resets heal cooldown")
	t.check(is_equal_approx(enemy.heal_charge, 0.75), "heal charge tracks cooldown progress")
	t.check(_step(enemy, 0.6, orbit, regen_cfg), "heal pulse once cooldown elapses unhit")
	t.check(not _step(enemy, 1.0, orbit, regen_cfg), "cooldown restarts after a pulse")
	t.check(not _step(_enemy(orbit), 5.0, orbit, regen_cfg), "non-regen enemies never pulse")


const MOTION := {"pull_floor": 0.5, "return_speed": 1.0, "wobble": 0.0, "wobble_speed": 0.0}


func _test_orbit_return() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var hurt := _enemy(orbit, Vector2.ZERO, 0.0, 10.0)
	for i in 10:
		_step(hurt, 0.1, orbit, {}, MOTION)
	t.check(hurt.orbit_scale == 1.0 and is_equal_approx(hurt.position.length(), orbit.point_at(hurt.t).length()), "losing hp does not change the orbit")
	var pulled := _enemy(orbit)
	pulled.orbit_scale = 0.5
	_step(pulled, 0.1, orbit, {}, MOTION)
	t.check(is_equal_approx(pulled.orbit_scale, 0.6), "a pulled enemy drifts back out at return_speed")
	t.check(is_equal_approx(pulled.position.length(), orbit.point_at(pulled.t).length() * 0.6), "position follows the pulled orbit")
	for i in 20:
		_step(pulled, 0.1, orbit, {}, MOTION)
	t.check(is_equal_approx(pulled.orbit_scale, 1.0), "it settles back on its orbit")
	var inner := _enemy(orbit)
	inner.track = 0.5
	_step(inner, 0.1, orbit, {})
	t.check(is_equal_approx(inner.position.length(), orbit.point_at(inner.t).length() * 0.5), "track scales the orbit an enemy rides")


func _test_jitter() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var a := _enemy(orbit)
	var b := _enemy(orbit)
	a.lane = -10.0
	b.lane = 10.0
	_step(a, 0.1, orbit, {}, MOTION)
	_step(b, 0.1, orbit, {}, MOTION)
	t.check(is_equal_approx(b.position.length() - a.position.length(), 20.0), "lanes offset enemies radially")
	var wobbly := _enemy(orbit)
	var motion := MOTION.merged({"wobble": 5.0, "wobble_speed": 10.0}, true)
	var offsets: Array = []
	for i in 10:
		_step(wobbly, 0.05, orbit, {}, motion)
		offsets.append(wobbly.position.length() - orbit.point_at(wobbly.t).length())
	t.check(offsets.max() - offsets.min() > 1.0 and offsets.max() <= 5.001 and offsets.min() >= -5.001, "wobble sways within its amplitude")


func _test_enemy_grid() -> void:
	var orbit := Orbit.new(400.0, 170.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var enemies: Array[Enemy] = []
	for i in 400:
		var enemy := _enemy(orbit)
		enemy.radius = rng.randf_range(6.0, 20.0)
		enemy.position = orbit.point_at(rng.randf() * TAU) * rng.randf_range(0.4, 1.05)
		enemy.hp = rng.randf_range(10.0, 90.0)
		enemies.append(enemy)
	var swarm := _swarm(enemies)
	var mismatches := 0
	for q in 300:
		var center := Vector2(rng.randf_range(-450.0, 450.0), rng.randf_range(-220.0, 220.0))
		var radius := rng.randf_range(5.0, 120.0)
		var brute := _brute_in_circle(enemies, center, radius)
		var fast := swarm.in_circle(center, radius)
		brute.sort_custom(func(x, y): return x.get_instance_id() < y.get_instance_id())
		fast.sort_custom(func(x, y): return x.get_instance_id() < y.get_instance_id())
		if brute != fast:
			mismatches += 1
	t.check(mismatches == 0, "swarm query returns exactly the brute-force hits (%d mismatches)" % mismatches)
	var near := swarm.scan_count(orbit.point_at(0.0), 30.0)
	t.check(near < enemies.size() / 4, "a small circle only scans nearby sectors (%d of %d)" % [near, enemies.size()])
	t.check(swarm.scan_count(Vector2.ZERO, 30.0) == enemies.size(), "a circle around the center scans everything")
	var expected := _brute_in_circle(enemies, Vector2(0, 170), 70.0).size()
	var healed := swarm.heal_pulse(Vector2(0, 170), 70.0, 0.1)
	t.check(expected > 0 and healed == expected, "heal pulse heals every damaged enemy in range (%d/%d)" % [healed, expected])


func _test_heal_pulse() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var near := _enemy(orbit, Vector2(300, 0), 0.0, 50.0)
	var far := _enemy(orbit, Vector2(-300, 0), 0.0, 50.0)
	near.since_hit = 1.0
	var enemies: Array[Enemy] = [near, far]
	t.check(_swarm(enemies).heal_pulse(Vector2(300, 0), 80.0, 0.3) == 1, "heal pulse reaches only enemies in radius")
	t.check(is_equal_approx(near.hp, 80.0) and is_equal_approx(far.hp, 50.0), "heal restores ratio of max hp in radius")
	t.check(near.since_hit == 1.0, "being healed does not reset hit timer")
	_swarm(enemies).heal_pulse(Vector2(300, 0), 80.0, 0.9)
	t.check(is_equal_approx(near.hp, 100.0), "heal is capped at max hp")


func _test_targeting_basics() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var far := _enemy(orbit, Vector2(300, 0), 0.0, 10.0)
	var near := _enemy(orbit, Vector2(0, 160), 10.0, 10.0)
	var enemies: Array[Enemy] = [far, near]
	t.check(_swarm(enemies).pick_target(200.0) == near, "only near enemy in short range")
	t.check(_swarm(enemies).pick_target(100.0) == null, "nothing in tiny range")
	t.check(_swarm(enemies).in_circle(Vector2(300, 0), 20.0).size() == 1, "circle hits only far enemy")
	near.take_damage(100.0)
	t.check(_swarm(enemies).pick_target(400.0) == far, "dead enemies are not targeted")
	var healer := _enemy(orbit, Vector2(100, 0), 0.0, 10.0, true)
	healer.heal_charge = 0.99
	enemies.append(healer)
	t.check(_swarm(enemies).pick_target(400.0) == far, "charging healer gets no targeting priority")
	healer.take_damage(1.0)
	t.check(healer.heal_charge == 0.0, "hit clears heal charge")


func _test_targeting_modes() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var a := _enemy(orbit, Vector2(100, 0), 30.0, 20.0)  # leader, closest
	var b := _enemy(orbit, Vector2(200, 0), 10.0, 50.0)  # trailer, strongest
	var c := _enemy(orbit, Vector2(350, 0), 20.0, 5.0)   # farthest, weakest
	var enemies: Array[Enemy] = [a, b, c]
	var expected := {"first": a, "last": b, "strongest": b, "weakest": c, "farthest": c, "closest": a}
	for mode in expected:
		t.check(_swarm(enemies).pick_target(400.0, mode) == expected[mode], "mode %s picks expected enemy" % mode)
	t.check(_swarm(enemies).pick_target(400.0) == a, "default mode is first")
	t.check(_swarm(enemies).pick_target(250.0, "farthest") == b, "farthest respects attack range")
	t.check(_swarm(enemies).pick_target(INF, "farthest") == c, "infinite range reaches everything")
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var swarm := _swarm(enemies)
	var picked := {}
	for i in 60:
		picked[swarm.pick_target(INF, "random", [], rng)] = true
	t.check(picked.size() == 3, "random picks every enemy in range sometimes")
	picked = {}
	for i in 60:
		picked[swarm.pick_target(250.0, "random", [], rng)] = true
	t.check(not picked.has(c) and picked.size() == 2, "random stays within range")
	b.type = "big"
	t.check(range(20).all(func(_i): return swarm.pick_target(INF, "random", ["big"], rng) == b), "random keeps the preferred types")


func _test_targeting_prefer_type() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var leader := _enemy(orbit, Vector2(100, 0), 30.0)
	var big_a := _enemy(orbit, Vector2(200, 0), 10.0)
	var big_b := _enemy(orbit, Vector2(250, 0), 20.0)
	big_a.type = "big"
	big_b.type = "big"
	var far_big := _enemy(orbit, Vector2(390, 0), 99.0)
	far_big.type = "big"
	var enemies: Array[Enemy] = [leader, big_a, big_b, far_big]
	t.check(_swarm(enemies).pick_target(300.0, "first", ["big"]) == big_b, "preferred type picked by mode within range")
	t.check(_swarm(enemies).pick_target(300.0, "first", []) == leader, "an empty preference ignores type")
	t.check(_swarm(enemies).pick_target(300.0, "first", ["regen"]) == leader, "falls back to all enemies when preferred type absent")
	t.check(_swarm(enemies).pick_target(150.0, "first", ["big"]) == leader, "preferred type out of range falls back")
	t.check(_swarm(enemies).pick_target(300.0, "first", ["elite", "big"]) == big_b, "a preference list falls through to its next type")
	var elite := _enemy(orbit, Vector2(150, 0), 1.0)
	elite.type = "elite"
	var with_elite: Array[Enemy] = [leader, big_a, big_b, elite]
	t.check(_swarm(with_elite).pick_target(300.0, "first", ["elite", "big"]) == elite, "earlier types in the list come first")


func _test_hit_plain_and_splash() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var target := _enemy(orbit, Vector2(300, 0))
	var neighbor := _enemy(orbit, Vector2(330, 0))
	var outsider := _enemy(orbit, Vector2(0, 160))
	var enemies: Array[Enemy] = [target, neighbor, outsider]
	Combat.apply_hit(_swarm(enemies), target, 10.0, [], ABILITIES)
	t.check(target.hp == 90.0 and neighbor.hp == 100.0, "plain hit damages only target")
	Combat.apply_hit(_swarm(enemies), target, 10.0, ["splash"], ABILITIES)
	t.check(target.hp == 80.0, "splash hit still deals full damage to target")
	t.check(neighbor.hp == 95.0 and outsider.hp == 100.0, "splash deals ratio damage within radius only")


func _test_slow() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var slowed := _enemy(orbit, Vector2.ZERO, 0.0, 100.0, false, 100.0)
	var normal := _enemy(orbit, Vector2.ZERO, 0.0, 100.0, false, 100.0)
	var enemies: Array[Enemy] = [slowed]
	Combat.apply_hit(_swarm(enemies), slowed, 1.0, ["slow"], ABILITIES)
	t.check(slowed.is_slowed(), "slow ability applies status")
	_step(slowed, 0.5, orbit, {})
	_step(normal, 0.5, orbit, {})
	t.check(is_equal_approx(slowed.traveled, normal.traveled * 0.5), "slowed enemy moves at factor speed")
	_step(slowed, 0.6, orbit, {})
	t.check(not slowed.is_slowed(), "slow expires after duration")


func _test_poison() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var regen_cfg := {"cooldown": 1.0, "radius": 80.0, "ratio": 0.3}
	var enemy := _enemy(orbit, Vector2.ZERO, 0.0, 100.0, true)
	var enemies: Array[Enemy] = [enemy]
	Combat.apply_hit(_swarm(enemies), enemy, 10.0, ["poison"], ABILITIES)
	t.check(enemy.is_poisoned(), "poison ability applies status")
	var pulsed := false
	for i in 15:
		pulsed = pulsed or _step(enemy, 0.1, orbit, regen_cfg)
	t.check(not pulsed, "poison ticks keep resetting regen cooldown")
	t.check(is_equal_approx(enemy.hp, 90.0 - 5.0 * 1.5), "poison deals dps_ratio * hit per second")
	for i in 10:
		_step(enemy, 0.1, orbit, regen_cfg)
	t.check(not enemy.is_poisoned(), "poison expires after duration")


func _test_projectile() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var target := _enemy(orbit, Vector2(100, 0))
	var missile := Projectile.new(Vector2.ZERO, target, 10.0, ["homing"], 100.0)
	t.check(not missile.step(0.5), "missile still flying before reaching target")
	t.check(is_equal_approx(missile.position.x, 50.0), "missile moves at its speed")
	target.position = Vector2(50, 40)
	t.check(missile.step(0.5) and missile.has_hit, "missile homes onto moved target")
	var doomed := _enemy(orbit, Vector2(300, 0))
	var orphan := Projectile.new(Vector2.ZERO, doomed, 10.0, ["homing"], 100.0)
	doomed.take_damage(1000.0)
	t.check(orphan.step(0.1) and not orphan.has_hit, "missile fizzles when target dies first")
	var gone := _enemy(orbit, Vector2(100, 0))
	var near := _enemy(orbit, Vector2(60, 30))
	var far := _enemy(orbit, Vector2(-200, 0))
	var rerouted := Projectile.new(Vector2.ZERO, gone, 10.0, ["homing"], 100.0)
	var field: Array[Enemy] = [gone, near, far]
	var swarm := _swarm(field)
	gone.take_damage(1000.0)
	t.check(not rerouted.step(0.1, swarm, 150.0) and rerouted.target == near, "a missile whose target died turns to the nearest living enemy within its retarget radius")
	var lost := Projectile.new(Vector2(250, 0), gone, 10.0, ["homing"], 100.0)
	t.check(lost.step(0.1, swarm, 50.0) and not lost.has_hit, "with none in reach it fizzles")
	t.check(float(t.load_config().abilities.homing.retarget_radius) > 0.0, "homing missiles retarget")
	var behind := _enemy(orbit, Vector2(200, 0))
	var blocker := _enemy(orbit, Vector2(100, 3))
	var aside := _enemy(orbit, Vector2(100, 40))
	var blocked := Projectile.new(Vector2.ZERO, behind, 10.0, ["homing"], 1000.0)
	var lane: Array[Enemy] = [behind, blocker, aside]
	t.check(blocked.step(0.5, _swarm(lane)) and blocked.has_hit and blocked.target == blocker, "a missile explodes on the first enemy in its way")
	t.check(blocked.position.distance_to(blocker.position) <= blocker.radius + Projectile.HIT_RADIUS, "it stops where it met the blocker")
	var clear := Projectile.new(Vector2.ZERO, behind, 10.0, ["homing"], 1000.0)
	var open_lane: Array[Enemy] = [behind, aside]
	t.check(clear.step(0.5, _swarm(open_lane)) and clear.target == behind, "with the way clear it reaches its target")


func _test_bullet() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var none: Array[Enemy] = []
	var bullet := Bullet.new(Vector2.ZERO, Vector2(100, 0), 10.0, [], 100.0, 150.0, Color.WHITE)
	t.check(bullet.step(0.5, _swarm(none)).is_empty() and is_equal_approx(bullet.position.x, 50.0), "bullet flies straight at its speed")
	var dodger := _enemy(orbit, Vector2(100, 40))
	var in_line := _enemy(orbit, Vector2(130, 0))
	var behind := _enemy(orbit, Vector2(140, 0))
	var field: Array[Enemy] = [behind, dodger, in_line]
	var hits := bullet.step(1.0, _swarm(field))
	t.check(hits.size() == 1 and hits[0] == in_line and bullet.is_done, "bullet hits the first enemy on its line, even past one step's length")
	var dead := _enemy(orbit, Vector2(30, 0))
	dead.take_damage(1000.0)
	var lone := Bullet.new(Vector2.ZERO, Vector2(1, 0), 10.0, [], 100.0, 150.0, Color.WHITE)
	var ghosts: Array[Enemy] = [dead]
	t.check(lone.step(1.0, _swarm(ghosts)).is_empty(), "bullet passes through dead enemies")
	t.check(lone.step(1.0, _swarm(ghosts)).is_empty() and lone.is_done, "bullet expires after its max distance")
	var row: Array[Enemy] = [_enemy(orbit, Vector2(40, 0)), _enemy(orbit, Vector2(70, 0)), _enemy(orbit, Vector2(100, 0))]
	var piercing := Bullet.new(Vector2.ZERO, Vector2(1, 0), 10.0, [], 1000.0, 150.0, Color.WHITE, 1)
	var pierced := piercing.step(1.0, _swarm(row))
	t.check(pierced.size() == 2 and pierced[0] == row[0] and pierced[1] == row[1] and piercing.is_done, "pierce 1 passes through one enemy and stops at the next")
	var deep: Array[Enemy] = [_enemy(orbit, Vector2(40, 0)), _enemy(orbit, Vector2(70, 0))]
	var through := Bullet.new(Vector2.ZERO, Vector2(1, 0), 10.0, [], 50.0, 150.0, Color.WHITE, 5)
	var first := through.step(1.0, _swarm(deep))
	t.check(first.size() == 1 and not through.is_done, "a piercing bullet keeps flying after a hit")
	_test_pierce_once()
	_test_scatter()


## Scatter turns the aim by a random angle in [min, max] degrees; positive is toward the target's motion.
func _test_scatter() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var aim := Vector2(100, 0)
	for velocity in [Vector2(0, 50), Vector2(0, -50)]:
		var ahead := true
		for i in 200:
			var heading := Bullet.scattered(aim, velocity, 0.0, 4.0, rng)
			var turn := rad_to_deg(aim.angle_to(heading)) * signf(velocity.y)
			ahead = ahead and turn >= -0.001 and turn <= 4.001
		t.check(ahead, "0~+4° scatter always leans toward the target's motion (velocity %s)" % velocity)
	var spread := []
	for i in 200:
		spread.append(rad_to_deg(aim.angle_to(Bullet.scattered(aim, Vector2.ZERO, -4.0, 4.0, rng))))
	t.check(spread.min() < -2.0 and spread.max() > 2.0 and spread.all(func(a): return absf(a) <= 4.001), "an even scatter spreads both ways")


## A pierced enemy is hit once per bullet, even when nothing else keeps its handle between steps (the swarm
## hands out a new handle object once the old one is freed) and it still overlaps the bullet's next steps.
func _test_pierce_once() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var swarm := EnemySwarm.new(orbit)
	swarm.add(_enemy(orbit, Vector2(40, 0)))  # no reference kept here
	var slow := Bullet.new(Vector2.ZERO, Vector2(1, 0), 1.0, [], 60.0, 300.0, Color.WHITE, 3).with_hit_radius(8.0)
	var count := 0
	for i in 30:
		count += slow.step(1.0 / 60.0, swarm).size()
	t.check(count == 1, "a piercing bullet hits each enemy once (got %d hits)" % count)


func _test_buckshot() -> void:
	var cfg: Dictionary = t.load_config()
	var build := TowerBuild.with_tower(TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true)), "gun", cfg.slot.towers.gun, cfg.muzzle)
	build = build.merged({"muzzles": [build.muzzles[0].merged({"level": int(cfg.slot.fusion.tech_level)}, true)]}, true)
	build = TowerFusion.with_tech(build, 0, "buckshot")
	var orbit := Orbit.new(300.0, 160.0)
	var swarm := _swarm([_enemy(orbit, Vector2(200, 0))])
	var towers := TowerSystem.new()
	towers.update(0.01, build, cfg.towers.gun, swarm, cfg.abilities, func(_e): pass)
	var shots := int(TowerBuild.muzzle_stats(build, 0, cfg.towers.gun, cfg.abilities).shots)
	t.check(towers.bullets.size() == shots and towers.bullets_fired == shots, "buckshot fires its whole fan at once")
	var angles := towers.bullets.map(func(b): return snappedf(b.direction.angle(), 0.001))
	t.check(angles.size() == shots and angles.min() < 0.0 and angles.max() > 0.0, "the fan spreads around the aim line")
	var beyond := _swarm([_enemy(orbit, Vector2(0, 2000))])
	var far_towers := TowerSystem.new()
	far_towers.update(0.01, build, cfg.towers.gun, beyond, cfg.abilities, func(_e): pass)
	t.check(far_towers.bullets.size() == shots, "buckshot fires even when no enemy is in range")


## Gun bullets scatter up to `jitter_deg` off the aim line (seeded), so a target moving away along
## its orbit is still hit now and then.
func _test_gun_jitter() -> void:
	var cfg: Dictionary = t.load_config()
	var build := TowerBuild.with_tower(TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true)), "gun", cfg.slot.towers.gun, cfg.muzzle)
	var orbit := Orbit.new(300.0, 160.0)
	var jitter := float(cfg.towers.gun.jitter_deg)
	var headings := func(tower_cfg: Dictionary, rng_seed: int) -> Array:
		var towers := TowerSystem.new()
		towers.rng.seed = rng_seed
		var swarm := _swarm([_enemy(orbit, Vector2(250, 0), 0.0, 1.0e9)])
		var angles: Array = []
		for i in 20:
			towers.update(0.001, build, tower_cfg, swarm, cfg.abilities, func(_e): pass)
			angles.append(rad_to_deg(towers.bullets.back().direction.angle()))
			towers.bullets.clear()
			towers.cooldowns[0] = 0.0
		return angles
	var scattered: Array = headings.call(cfg.towers.gun, 7)
	t.check(jitter > 0.0 and scattered.all(func(a): return absf(a) <= jitter + 0.001), "gun bullets stay within the jitter angle")
	t.check(scattered.max() - scattered.min() > jitter * 0.5, "and scatter around the aim line")
	t.check(headings.call(cfg.towers.gun, 7) == scattered, "the scatter is seeded")
	var steady: Array = headings.call(cfg.towers.gun.merged({"jitter_deg": 0.0}, true), 7)
	t.check(steady.all(func(a): return is_zero_approx(a)), "without jitter every bullet flies down the aim line")


## Sticky lines: straight patches from the base outward (east; + west; + north and south as the level rises),
## laid with no target, on for `on_seconds` then off for the ability's `off_seconds`, over and over.
## Enemies within `radius` of a line are slowed hard while it is on.
func _test_sticky() -> void:
	var cfg: Dictionary = t.load_config()
	var sticky: Dictionary = cfg.abilities.sticky
	var orbit := Orbit.new(300.0, 160.0)
	var east := _enemy(orbit, Vector2(250, float(sticky.radius) * 0.5), 0.0, 1000.0)
	var west := _enemy(orbit, Vector2(-250, 0), 0.0, 1000.0)
	var north := _enemy(orbit, Vector2(0, -150), 0.0, 1000.0)
	var off_line := _enemy(orbit, Vector2(200, 150), 0.0, 1000.0)
	var swarm := _swarm([east, west, north, off_line])
	var lv3 := DpsBench.build(cfg, [{"kind": "slower", "level": 3, "tech": "sticky"}])
	var towers := TowerSystem.new()
	towers.update(0.05, lv3, cfg.towers.gun, swarm, cfg.abilities, func(_e): pass)
	t.check(towers.zones.size() == 1, "a Lv3 sticky lays one line, with no target needed")
	t.check(east.slow_left > 0.0 and west.slow_left == 0.0 and north.slow_left == 0.0 and off_line.slow_left == 0.0, "the Lv3 line runs east: only enemies near it are slowed")
	t.check(east.hp == 1000.0, "the line deals no damage")
	var stats3 := TowerBuild.muzzle_stats(lv3, 0, cfg.towers.gun, cfg.abilities)
	for i in roundi(stats3.patch_seconds / 0.1) + 1:
		towers.update(0.1, lv3, cfg.towers.gun, swarm, cfg.abilities, func(_e): pass)
	t.check(towers.zones.is_empty(), "the line goes off after on_seconds")
	for i in roundi(float(sticky.off_seconds) / 0.1) + 1:
		towers.update(0.1, lv3, cfg.towers.gun, swarm, cfg.abilities, func(_e): pass)
	t.check(towers.zones.size() == 1, "and comes back on after off_seconds")
	var lv4 := DpsBench.build(cfg, [{"kind": "slower", "level": 4, "tech": "sticky"}])
	var lv5 := DpsBench.build(cfg, [{"kind": "slower", "level": 5, "tech": "sticky"}])
	var four := TowerSystem.new()
	four.update(0.05, lv4, cfg.towers.gun, _swarm([]), cfg.abilities, func(_e): pass)
	var five := TowerSystem.new()
	var swarm5 := _swarm([_enemy(orbit, Vector2(-250, 0), 0.0, 1000.0), _enemy(orbit, Vector2(0, -150), 0.0, 1000.0), _enemy(orbit, Vector2(0, 150), 0.0, 1000.0)])
	five.update(0.05, lv5, cfg.towers.gun, swarm5, cfg.abilities, func(_e): pass)
	t.check(four.zones.size() == 2 and five.zones.size() == 4, "Lv4 lays east and west lines, Lv5 all four directions")
	t.check(range(3).all(func(i): return swarm5.enemy_at(i).slow_left > 0.0), "Lv5 lines slow enemies west, north and south")
	var on: Array = [3, 4, 5].map(func(level): return TowerBuild.muzzle_stats(DpsBench.build(cfg, [{"kind": "slower", "level": level, "tech": "sticky"}]), 0, cfg.towers.gun, cfg.abilities))
	t.check(on.map(func(st): return st.patch_seconds) == [5.0, 7.5, 10.0], "lines stay on 5 → 7.5 → 10 s")
	t.check(on.all(func(st): return is_equal_approx(st.interval, st.patch_seconds + float(sticky.off_seconds))) and float(sticky.off_seconds) == 5.0, "then off 5 s (interval = on + off)")
	t.check(on.map(func(st): return st.patch_lines) == [1, 2, 4], "1 → 2 → 4 lines")
	t.check(on.map(func(st): return st.patch_blast_mult) == [4.0, 5.0, 6.0], "line blasts hit for 4 → 5 → 6 × the blast")
	t.check(float(sticky.radius) == 49.0, "lines are 49 px either side")
	var sticky_stats: Dictionary = on[2]
	var plain_stats := TowerBuild.muzzle_stats(DpsBench.build(cfg, [{"kind": "slower", "level": 5}]), 0, cfg.towers.gun, cfg.abilities)
	t.check(plain_stats.patch_blast_mult == 0.0, "towers without sticky have no line blast")
	t.check(is_equal_approx(sticky_stats.patch_slow_pct, 90.0) and plain_stats.patch_seconds == 0.0 and plain_stats.patch_lines == 0, "sticky stats carry a 90%% slow")
	var tractor_stats := TowerBuild.muzzle_stats(DpsBench.build(cfg, [{"kind": "missile", "level": 5, "tech": "tractor"}]), 0, cfg.towers.gun, cfg.abilities)
	t.check(tractor_stats.hold_seconds == float(cfg.abilities.tractor.hold_seconds) and sticky_stats.hold_seconds == 0.0, "tractor stats carry how long they hold a bullet")
	t.check(sticky_stats.damage == 0.0, "a sticky line itself deals no damage")
	_test_sticky_blast(cfg)


## A splash blast that reaches a sticky line sets off the part of the line near it: the line's `blast_mult` × its
## damage to every enemy on the line within the blast's reach (credited to the same tower), once each.
func _test_sticky_blast(cfg: Dictionary) -> void:
	var sticky: Dictionary = cfg.abilities.sticky
	var orbit := Orbit.new(600.0, 300.0)
	var near := _enemy(orbit, Vector2(400, 30), 0.0, 1000.0)
	var blasted := _enemy(orbit, Vector2(400, 0), 0.0, 1000.0)
	var far := _enemy(orbit, Vector2(100, 0), 0.0, 1000.0)
	var swarm := _swarm([near, blasted, far])
	var towers := TowerSystem.new()
	towers.zones = [TowerSystem.sticky_line(Vector2.RIGHT, sticky, 2.0, 4.0)]
	var empty := TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true))
	towers.update(0.1, empty, cfg.towers.gun, swarm, cfg.abilities, func(_e): pass)
	t.check(near.hp == 1000.0, "a line alone deals no damage")
	towers.projectiles.append(Projectile.new(Vector2(400, -200), blasted, 10.0, ["homing", "splash"], 1e6).with_splash_radius(20.0).from_tower(7))
	towers.update(0.1, empty, cfg.towers.gun, swarm, cfg.abilities, func(_e): pass)
	var extra := 10.0 * 4.0
	t.check(is_equal_approx(1000.0 - near.hp, extra), "a blast on the line sets off the line around it, reaching enemies the blast missed")
	t.check(is_equal_approx(1000.0 - blasted.hp, 10.0 + extra), "enemies in both take both, once each")
	t.check(far.hp == 1000.0, "the far part of the line stays quiet")
	t.check(is_equal_approx(float(towers.damage_by_tower.get(7, 0.0)), 3000.0 - near.hp - blasted.hp - far.hp), "line blasts are credited to the blasting tower")


## Frost spray hits every enemy in a close cone toward its target, slows them, and hits slowed ones harder.
func _test_frost() -> void:
	var cfg: Dictionary = t.load_config()
	var frost: Dictionary = cfg.abilities.frost
	var build := TowerBuild.with_tower(TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true)), "slower", cfg.slot.towers.slower, cfg.muzzle)
	build = TowerFusion.with_tech(build.merged({"muzzles": [build.muzzles[0].merged({"level": 3}, true)]}, true), 0, "frost")
	var stats := TowerBuild.muzzle_stats(build, 0, cfg.towers.gun, cfg.abilities)
	var orbit := Orbit.new(300.0, 160.0)
	var reach := float(stats.range) * 0.8
	var ahead := _enemy(orbit, Vector2(reach, 0), 1.0, 1000.0)
	var beside := _enemy(orbit, Vector2(reach, 0).rotated(deg_to_rad(float(frost.cone_deg) * 0.4)), 0.0, 1000.0)
	var behind := _enemy(orbit, Vector2(-reach, 0), 0.0, 1000.0)
	var far := _enemy(orbit, Vector2(float(stats.range) * 1.5, 0), 0.0, 1000.0)
	beside.apply_slow(5.0, 0.5)
	var swarm := _swarm([ahead, beside, behind, far])
	TowerSystem.new().update(0.05, build, cfg.towers.gun, swarm, cfg.abilities, func(_e): pass)
	t.check(ahead.hp < 1000.0 and beside.hp < 1000.0 and behind.hp == 1000.0 and far.hp == 1000.0, "the spray hits the cone toward its target, within its short range")
	t.check(ahead.slow_left > 0.0, "and slows what it hits")
	t.check(is_equal_approx(1000.0 - beside.hp, (1000.0 - ahead.hp) * float(frost.slowed_bonus)), "enemies already slowed take bonus damage")


## Towers tally the hp they removed (overkill not counted) and the enemies they killed, by tower `id`.
func _test_tower_tally() -> void:
	var cfg: Dictionary = t.load_config()
	var build := TowerBuild.with_tower(TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true)), "gun", cfg.slot.towers.gun, cfg.muzzle)
	build = build.merged({"muzzles": [build.muzzles[0].merged({"id": 7}, true)]}, true)
	var orbit := Orbit.new(300.0, 160.0)
	var victim := _enemy(orbit, Vector2(100, 0), 0.0, 10.0)
	var swarm := _swarm([victim])
	var towers := TowerSystem.new()
	for i in 100:
		towers.update(0.05, build, cfg.towers.gun.merged({"jitter_deg": 0.0}, true), swarm, cfg.abilities, func(_e): pass)
		if victim.is_dead():
			break
	t.check(is_equal_approx(float(towers.damage_by_tower.get(7, 0.0)), 10.0), "a tower is credited the hp it removed, not its overkill (got %s)" % towers.damage_by_tower)
	t.check(int(towers.kills_by_tower.get(7, 0)) == 1, "and the enemies it killed")
	var target := _enemy(orbit, Vector2(100, 0), 0.0, 1000.0)
	var neighbor := _enemy(orbit, Vector2(100, 20), 0.0, 1000.0)
	var blast := TowerSystem.new()
	blast.projectiles.append(Projectile.new(Vector2(100, 0), target, 10.0, ["homing", "splash"], 350.0).with_splash_radius(40.0).from_tower(3))
	blast.update(0.01, TowerBuild.create("gun", {"count": 0, "default_targeting": "first"}), {"damage": 1, "interval": 1, "range": 1}, _swarm([target, neighbor]), ABILITIES.merged({"homing": {"speed": 350.0}, "splash": ABILITIES.splash.merged({"color": "#ffffff"})}, true), func(_e): pass)
	t.check(is_equal_approx(float(blast.damage_by_tower.get(3, 0.0)), 10.0 + 10.0 * float(ABILITIES.splash.ratio)), "a blast credits the splash on neighbors too")


## A missile's blast uses the radius its muzzle had when it fired (cluster blasts widen with level).
func _test_cluster_radius() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var target := _enemy(orbit, Vector2(100, 0), 0.0, 1000.0)
	var neighbor := _enemy(orbit, Vector2(100, 50), 0.0, 1000.0)
	var swarm := _swarm([target, neighbor])
	var towers := TowerSystem.new()
	towers.projectiles.append(Projectile.new(Vector2(100, 0), target, 10.0, ["homing", "splash"], 350.0).with_splash_radius(40.0))
	towers.update(0.01, TowerBuild.create("gun", {"count": 0, "default_targeting": "first"}), {"damage": 1, "interval": 1, "range": 1}, swarm, ABILITIES.merged({"homing": {"speed": 350.0}, "splash": ABILITIES.splash.merged({"color": "#ffffff"})}, true), func(_e): pass)
	t.check(target.hp < 1000.0 and neighbor.hp == 1000.0, "a small blast misses a neighbor 50 away")
	towers.projectiles.append(Projectile.new(Vector2(100, 0), target, 10.0, ["homing", "splash"], 350.0).with_splash_radius(60.0))
	towers.update(0.01, TowerBuild.create("gun", {"count": 0, "default_targeting": "first"}), {"damage": 1, "interval": 1, "range": 1}, swarm, ABILITIES.merged({"homing": {"speed": 350.0}, "splash": ABILITIES.splash.merged({"color": "#ffffff"})}, true), func(_e): pass)
	t.check(neighbor.hp < 1000.0, "a wide blast reaches it")


## Our bullets near a tractor missile curve toward the enemy it chases and fly free while held (up to
## `hold_seconds`), so held bullets reach past the tower's range. The missile itself only hits its target.
func _test_tractor() -> void:
	var cfg: Dictionary = t.load_config()
	var tractor: Dictionary = cfg.abilities.tractor
	var bent := Bullet.new(Vector2.ZERO, Vector2(1, 0), 1.0, [], 900.0, 300.0, Color.WHITE)
	bent.pull(Vector2(50, 50), 0.1, 0.1, 4.0)
	t.check(is_equal_approx(bent.direction.angle(), 0.1), "a held bullet turns toward the point, at most the turn limit")
	bent.pull(Vector2(0, 50), PI, 0.1, 4.0)
	t.check(bent.direction.is_equal_approx(Vector2(0, 1)), "with turn to spare it heads straight at it")
	var orbit := Orbit.new(300.0, 160.0)
	var rider := Bullet.new(Vector2.ZERO, Vector2(1, 0), 1.0, ["ride"], 900.0, 300.0, Color.WHITE).ride_on(orbit, PI / 2.0, 10.0)
	rider.is_riding = true
	rider.pull(Vector2(0, 20), PI, 0.1, 4.0)
	t.check(rider.direction == Vector2(1, 0), "a bullet riding the orbit never bends")
	var empty := TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true))
	var towers := TowerSystem.new()
	var swarm := _swarm([_enemy(orbit, Vector2(0, 280), 0.0, 1000.0)])
	towers.projectiles.append(Projectile.new(Vector2(60, -40), swarm.enemy_at(0), 1.0, ["homing", "tractor"], 1.0).with_pierce_bonus(2))
	towers.bullets.append(Bullet.new(Vector2.ZERO, Vector2(1, 0), 1.0, [], 100.0, 300.0, Color.WHITE))
	var far_origin := Vector2(0, -float(tractor.radius) * 3.0)
	var far := Bullet.new(far_origin, far_origin + Vector2(1, 0), 1.0, [], 100.0, 300.0, Color.WHITE)
	towers.bullets.append(far)
	towers.update(0.1, empty, cfg.towers.gun, swarm, cfg.abilities, func(_e): pass)
	var held: Bullet = towers.bullets[0]
	t.check(held.direction.y > 0.0, "bullets near a tractor missile bend toward the enemy it chases, not toward the missile")
	t.check(held.distance_left == 300.0, "a held bullet spends no flight distance")
	t.check(is_equal_approx(held.position.length(), 100.0 * 0.1 * float(tractor.held_speed_mult)) and float(tractor.held_speed_mult) < 1.0, "and flies slower while held")
	t.check(float(tractor.radius) >= 150.0, "tractor missiles catch bullets within a wide radius")
	t.check(far.direction == Vector2(1, 0) and is_equal_approx(far.distance_left, 300.0 - 10.0), "bullets beyond the radius fly on as usual")
	t.check(held.pierce_left == 2 and far.pierce_left == 0, "a caught bullet gains the catching missile's pierce bonus")
	towers.update(0.1, empty, cfg.towers.gun, swarm, cfg.abilities, func(_e): pass)
	t.check(held.pierce_left == 2, "only once, however long it is held")
	var long := Bullet.new(Vector2.ZERO, Vector2(1, 0), 1.0, [], 100.0, 1000.0, Color.WHITE)
	var hold := float(tractor.hold_seconds)
	for i in roundi(hold / 0.1) + 5:
		long.pull(Vector2(0, 1000), 0.0, 0.1, hold)
		long.step(0.1, _swarm([]))
	t.check(is_equal_approx(long.distance_left, 1000.0 - 5.0 * 100.0 * 0.1), "holding stops after hold_seconds; then the bullet spends distance again")
	var build := TowerFusion.with_tech(TowerBuild.with_tower(empty, "missile", cfg.slot.towers.missile, cfg.muzzle), 0, "tractor")
	var hit_swarm := _swarm([_enemy(orbit, Vector2(100, 0), 0.0, 1000.0), _enemy(orbit, Vector2(100, 20), 0.0, 1000.0)])
	var shooter := TowerSystem.new()
	for i in roundi((float(tractor.circle_seconds) + 2.0) / 0.05):
		shooter.update(0.05, build, cfg.towers.gun, hit_swarm, cfg.abilities, func(_e): pass)
		if hit_swarm.enemy_at(0).hp < 1000.0:
			break
	var stats := TowerBuild.muzzle_stats(build, 0, cfg.towers.gun, cfg.abilities)
	t.check(is_equal_approx(1000.0 - hit_swarm.enemy_at(0).hp, stats.damage), "a tractor missile deals its own damage")
	t.check(hit_swarm.enemy_at(1).hp == 1000.0 and hit_swarm.enemy_at(0).orbit_scale == 1.0 and hit_swarm.enemy_at(0).slow_left == 0.0, "and neither splashes, pulls nor slows")
	_test_tractor_circling(cfg)


## A tractor missile that reaches its target circles it at `circle_radius` for `circle_seconds`, passing
## through other enemies, then strikes it. Its pierce bonus grows 1, 2, 4 over Lv3–5.
func _test_tractor_circling(cfg: Dictionary) -> void:
	var tractor: Dictionary = cfg.abilities.tractor
	var orbit := Orbit.new(300.0, 160.0)
	var swarm := _swarm([_enemy(orbit, Vector2(100, 0), 0.0, 1000.0), _enemy(orbit, Vector2(50, 0), 0.0, 1000.0)])
	var target: Enemy = swarm.enemy_at(0)
	var missile := Projectile.new(Vector2.ZERO, target, 1.0, ["homing", "tractor"], 200.0).circling(30.0, 2.0)
	var angles: Array = []
	var is_done := false
	for i in 15:
		is_done = missile.step(0.1, swarm) or is_done
		angles.append((missile.position - target.position).angle())
	t.check(not is_done and not missile.has_hit, "a circling missile passes blockers and does not strike before its circle time")
	t.check(absf(missile.position.distance_to(target.position) - 30.0) < 1.0, "it circles at circle_radius")
	t.check(not is_equal_approx(angles[10], angles[14]), "and goes around the target")
	for i in 20:
		if missile.step(0.1, swarm):
			break
	t.check(missile.has_hit and missile.target == target, "after circle_seconds it strikes its target")
	var bonuses: Array = []
	for level in [3, 4, 5]:
		var build := DpsBench.build(cfg, [{"kind": "missile", "level": level, "tech": "tractor"}])
		bonuses.append(TowerBuild.muzzle_stats(build, 0, cfg.towers.gun, cfg.abilities).pierce_bonus)
	t.check(bonuses == [1, 2, 4], "tractor pierce bonus is 1, 2, 4 at Lv3–5 (got %s)" % [bonuses])
	t.check(float(tractor.circle_radius) > 0.0 and float(tractor.circle_seconds) > 0.0, "circling is set in config")


## A riding bullet ("ride" ability) turns onto the orbit at its first hit and flies against the enemy flow
## (decreasing t), piercing the enemies on that orbit for up to `angle` × the hit's orbit size.
func _test_orbit_ride() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var on_orbit := func(t_value: float, scale: float) -> Enemy:
		var enemy := _enemy(orbit, orbit.point_at(t_value) * scale, 0.0, 1000.0)
		enemy.t = t_value
		enemy.orbit_scale = scale
		return enemy
	var target: Enemy = on_orbit.call(0.0, 1.0)
	var upstream: Array[Enemy] = [on_orbit.call(-0.2, 1.0), on_orbit.call(-0.4, 1.0)]
	var downstream: Enemy = on_orbit.call(0.2, 1.0)
	var far: Enemy = on_orbit.call(-1.0, 1.0)
	var field: Array[Enemy] = [target, downstream, far]
	field.append_array(upstream)
	var bullet := Bullet.new(Vector2.ZERO, target.position, 10.0, ["ride"], 600.0, 400.0, Color.WHITE, 5).ride_on(orbit, 0.5, 10.0)
	var swarm := _swarm(field)
	var hits: Array[Enemy] = []
	for i in 40:
		hits.append_array(bullet.step(0.05, swarm))
		if bullet.is_done:
			break
	t.check(hits.size() == 3 and hits[0] == target and upstream.all(func(e): return e in hits), "a riding bullet turns onto the orbit at its first hit and pierces the enemies coming toward it")
	t.check(not downstream in hits and not far in hits and bullet.is_done, "it never flies with the flow and stops after its ride angle")
	var lane_target: Enemy = on_orbit.call(0.0, 1.0)
	var off_lane: Enemy = on_orbit.call(-0.2, 1.0)
	lane_target.position = orbit.point_at(0.0) + orbit.point_at(0.0).normalized() * 12.0
	off_lane.position = orbit.point_at(-0.2) - orbit.point_at(-0.2).normalized() * 12.0
	var lanes: Array[Enemy] = [lane_target, off_lane]
	var lane_bullet := Bullet.new(Vector2.ZERO, lane_target.position, 10.0, ["ride"], 600.0, 400.0, Color.WHITE, 5).ride_on(orbit, 0.5, 10.0)
	var lane_swarm := _swarm(lanes)
	var lane_hits: Array[Enemy] = []
	for i in 40:
		lane_hits.append_array(lane_bullet.step(0.05, lane_swarm))
	t.check(off_lane in lane_hits, "it rides the orbit's center line, reaching enemies in other lanes")
	var inner_target: Enemy = on_orbit.call(0.0, 0.5)
	var inner_next: Enemy = on_orbit.call(-0.4, 0.5)
	var inner: Array[Enemy] = [inner_target, inner_next]
	var short := Bullet.new(Vector2.ZERO, inner_target.position, 10.0, ["ride"], 600.0, 400.0, Color.WHITE, 5).ride_on(orbit, 0.5, 10.0)
	var inner_swarm := _swarm(inner)
	var inner_hits: Array[Enemy] = []
	for i in 40:
		inner_hits.append_array(short.step(0.05, inner_swarm))
	t.check(inner_hits == [inner_target] and short.is_done, "on a smaller orbit (inner or pulled) the ride is shorter")
	var cfg: Dictionary = t.load_config()
	var thin := Bullet.new(Vector2.ZERO, Vector2(400, 0), 10.0, [], 600.0, 400.0, Color.WHITE)
	var side := _enemy(orbit, Vector2(100, 12), 0.0, 1000.0)
	var hits_thin := thin.step(0.5, _swarm([side]))
	var wide := Bullet.new(Vector2.ZERO, Vector2(400, 0), 10.0, [], 600.0, 400.0, Color.WHITE).with_hit_radius(8.0)
	t.check(hits_thin.is_empty() and wide.step(0.5, _swarm([side])) == [side], "a wide bullet hits enemies a thin one passes by")
	var gun := TowerBuild.with_tower(TowerBuild.create("gun", cfg.muzzle.merged({"count": 0}, true)), "gun", cfg.slot.towers.gun, cfg.muzzle)
	gun = gun.merged({"muzzles": [gun.muzzles[0].merged({"level": int(cfg.slot.fusion.tech_level)}, true)]}, true)
	var sniper := TowerFusion.with_tech(gun, 0, "sniper")
	var towers := TowerSystem.new()
	towers.update(0.01, sniper, cfg.towers.gun, _swarm([_enemy(orbit, Vector2(200, 0), 0.0, 1000.0)]), cfg.abilities, func(_e): pass)
	var radius := float(TowerBuild.muzzle_stats(sniper, 0, cfg.towers.gun, cfg.abilities).bullet_radius)
	t.check(towers.bullets.size() == 1 and towers.bullets[0].hit_radius == radius and radius > Bullet.HIT_RADIUS, "a sniper tower fires its wide bullets")


func _test_aim_lead() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var runner := _enemy(orbit, Vector2.ZERO, 0.0, 100.0, false, 50.0)
	var start := runner.position
	_step(runner, 0.1, orbit, {})
	t.check(runner.velocity.distance_to((runner.position - start) / 0.1) < 0.01, "enemy tracks its velocity")
	var at := Vector2(0, 100)
	var vel := Vector2(20, 0)
	t.check(Bullet.aim_point(at, vel, 100.0, 0.0) == at, "lead 0 aims at the current position")
	t.check(Bullet.aim_point(at, vel, 100.0, 1.0).is_equal_approx(Vector2(20, 100)), "lead 1 aims where the target will be on arrival")
	t.check(Bullet.aim_point(at, vel, 100.0, 0.5).is_equal_approx(Vector2(10, 100)), "partial lead aims in between")


func _test_tower_delivery() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var muzzle_cfg := {"max": 3, "ability_slots": 2, "default_targeting": "first", "exclusive_abilities": ["homing", "laser"]}
	var build := TowerBuild.create("gun", muzzle_cfg)
	var target := _enemy(orbit, Vector2(0, 150))
	var swarm := _swarm([target])
	var plain := TowerSystem.new()
	plain.update(0.0, build, TOWER, swarm, ABILITIES, func(_e): pass)
	t.check(target.hp == 100.0 and plain.bullets.size() == 1, "plain muzzle fires a bullet instead of hitting instantly")
	for i in 20:
		plain.update(0.1, build, TOWER, swarm, ABILITIES, func(_e): pass)
	t.check(target.hp < 100.0, "bullet reaches a target standing still")
	t.check(plain.bullets_fired > 0 and plain.bullets_hit > 0 and plain.bullets_hit <= plain.bullets_fired, "tower counts bullets fired and hit")
	var laser_target := _enemy(orbit, Vector2(0, 150))
	var laser := TowerSystem.new()
	laser.update(0.0, TowerBuild.with_ability(build, 0, "laser", muzzle_cfg), TOWER, _swarm([laser_target]), ABILITIES, func(_e): pass)
	t.check(is_equal_approx(laser_target.hp, 100.0 - 10.0 * 0.5) and laser.bullets.is_empty(), "laser hits instantly with its damage trade-off")


func _test_elite_enemy() -> void:
	var cfg: Dictionary = t.load_config()
	var elite := EnemyFactory.create("elite", cfg.enemies.elite, Orbit.new(300.0, 160.0))
	t.check(elite.type == "elite" and elite.max_hp >= float(cfg.enemies.big.hp) * 3.0, "the elite is its own sturdy enemy type (several big enemies worth of hp)")
	t.check(int(cfg.enemies.elite.bounty.gold) > 0 and int(cfg.enemies.elite.first_kill_shards) > 0, "elites carry a gold bounty and first-kill shards")
