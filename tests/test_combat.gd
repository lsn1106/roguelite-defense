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
	_test_orbit_shrink()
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
	_test_tower_delivery()
	_test_elite_enemy()
	_test_chests()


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


const MOTION := {"min_scale": 0.5, "shrink_speed": 1.0, "wobble": 0.0, "wobble_speed": 0.0}


func _test_orbit_shrink() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var full := _enemy(orbit, Vector2.ZERO, 0.0, 100.0)
	var hurt := _enemy(orbit, Vector2.ZERO, 0.0, 50.0)
	_step(full, 0.1, orbit, {}, MOTION)
	_step(hurt, 0.1, orbit, {}, MOTION)
	t.check(is_equal_approx(full.position.length(), orbit.point_at(full.t).length()), "full-hp enemy rides the orbit")
	t.check(is_equal_approx(hurt.orbit_scale, 0.9), "orbit scale moves toward its target at shrink_speed")
	for i in 20:
		_step(hurt, 0.1, orbit, {}, MOTION)
	t.check(is_equal_approx(hurt.orbit_scale, 0.75), "scale settles at min_scale + (1 - min_scale) * hp ratio")
	t.check(is_equal_approx(hurt.position.length(), orbit.point_at(hurt.t).length() * 0.75), "position follows the shrunken orbit")
	hurt.heal(50.0)
	for i in 20:
		_step(hurt, 0.1, orbit, {}, MOTION)
	t.check(is_equal_approx(hurt.orbit_scale, 1.0), "healing pushes the enemy back out")
	var plain := _enemy(orbit, Vector2.ZERO, 0.0, 10.0)
	_step(plain, 0.1, orbit, {})
	t.check(plain.orbit_scale == 1.0, "no motion config -> no shrink")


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
	t.check(_swarm(enemies).pick_target(300.0, "first", "big") == big_b, "preferred type picked by mode within range")
	t.check(_swarm(enemies).pick_target(300.0, "first", "any") == leader, "'any' ignores type")
	t.check(_swarm(enemies).pick_target(300.0, "first", "regen") == leader, "falls back to all enemies when preferred type absent")
	t.check(_swarm(enemies).pick_target(150.0, "first", "big") == leader, "preferred type out of range falls back")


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


func _test_bullet() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var none: Array[Enemy] = []
	var bullet := Bullet.new(Vector2.ZERO, Vector2(100, 0), 10.0, [], 100.0, 150.0, Color.WHITE)
	t.check(bullet.step(0.5, _swarm(none)) == null and is_equal_approx(bullet.position.x, 50.0), "bullet flies straight at its speed")
	var dodger := _enemy(orbit, Vector2(100, 40))
	var in_line := _enemy(orbit, Vector2(130, 0))
	var behind := _enemy(orbit, Vector2(140, 0))
	var field: Array[Enemy] = [behind, dodger, in_line]
	var hit := bullet.step(1.0, _swarm(field))
	t.check(hit == in_line and bullet.is_done, "bullet hits the first enemy on its line, even past one step's length")
	var dead := _enemy(orbit, Vector2(30, 0))
	dead.take_damage(1000.0)
	var lone := Bullet.new(Vector2.ZERO, Vector2(1, 0), 10.0, [], 100.0, 150.0, Color.WHITE)
	var ghosts: Array[Enemy] = [dead]
	t.check(lone.step(1.0, _swarm(ghosts)) == null, "bullet passes through dead enemies")
	t.check(lone.step(1.0, _swarm(ghosts)) == null and lone.is_done, "bullet expires after its max distance")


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
	var orbit := Orbit.new(300.0, 160.0)
	var cfg := {"hp": 100.0, "speed": 50.0, "radius": 8.0, "color": "#ffffff", "xp": 2}
	var elite_cfg := {"hp_mult": 5.0, "radius_mult": 1.5, "speed_mult": 0.8, "xp_mult": 4}
	var elite := EnemyFactory.create("normal", cfg, orbit, elite_cfg)
	t.check(elite.is_elite and elite.max_hp == 500.0, "elite multiplies base hp")
	t.check(elite.radius == 12.0 and elite.speed == 40.0 and elite.xp == 8, "elite scales radius, speed and xp")
	t.check(not EnemyFactory.create("normal", cfg, orbit).is_elite, "enemies are not elite by default")
	t.check(EnemyFactory.create("normal", cfg, orbit, elite_cfg, 3.0).max_hp == 1500.0, "hp scale stacks with elite hp")


func _test_chests() -> void:
	var field := ChestField.new()
	var chest_cfg := {"hp": 20.0, "lifetime": 5.0, "radius": 10.0}
	field.spawn(Vector2(100, 0), chest_cfg, 3)
	field.spawn(Vector2(-100, 0), chest_cfg, 1)
	t.check(field.hit(Vector2(100, 0), 30.0, 10.0).is_empty(), "chest survives a partial hit")
	var broken := field.hit(Vector2(100, 0), 30.0, 10.0)
	t.check(broken.size() == 1 and broken[0].reward_count == 3, "chest breaks when hp runs out and reports its reward")
	t.check(field.chests.size() == 1, "broken chest is removed")
	field.update(4.0)
	t.check(field.chests.size() == 1, "chest stays before lifetime ends")
	field.update(1.5)
	t.check(field.chests.is_empty(), "chest expires after lifetime")
