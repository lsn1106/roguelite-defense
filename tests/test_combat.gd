extends RefCounted
## Enemies, targeting, hit effects, projectiles.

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
	_test_enemy_regen()
	_test_heal_pulse()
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


func _enemy(orbit: Orbit, position := Vector2.ZERO, traveled := 0.0, hp := 100.0, is_regen := false, speed := 0.0) -> Enemy:
	var cfg := {"hp": 100.0, "speed": speed, "radius": 8.0, "color": "#ffffff", "regen": is_regen}
	var enemy := Enemy.new("normal", cfg, orbit)
	if position != Vector2.ZERO:
		enemy.position = position
	enemy.traveled = traveled
	enemy.hp = hp
	return enemy


func _test_enemy_regen() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var regen_cfg := {"cooldown": 2.0, "radius": 80.0, "ratio": 0.3}
	var enemy := _enemy(orbit, Vector2.ZERO, 0.0, 100.0, true)
	t.check(not enemy.step(1.5, orbit, regen_cfg), "no heal pulse before cooldown")
	enemy.take_damage(10.0)
	t.check(not enemy.step(1.5, orbit, regen_cfg), "hit resets heal cooldown")
	t.check(is_equal_approx(enemy.heal_charge, 0.75), "heal charge tracks cooldown progress")
	t.check(enemy.step(0.6, orbit, regen_cfg), "heal pulse once cooldown elapses unhit")
	t.check(not enemy.step(1.0, orbit, regen_cfg), "cooldown restarts after a pulse")
	t.check(not _enemy(orbit).step(5.0, orbit, regen_cfg), "non-regen enemies never pulse")


func _test_heal_pulse() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var near := _enemy(orbit, Vector2(300, 0), 0.0, 50.0)
	var far := _enemy(orbit, Vector2(-300, 0), 0.0, 50.0)
	near.since_hit = 1.0
	var enemies: Array[Enemy] = [near, far]
	t.check(Combat.heal_pulse(enemies, Vector2(300, 0), 80.0, 0.3) == 1, "heal pulse reaches only enemies in radius")
	t.check(is_equal_approx(near.hp, 80.0) and is_equal_approx(far.hp, 50.0), "heal restores ratio of max hp in radius")
	t.check(near.since_hit == 1.0, "being healed does not reset hit timer")
	Combat.heal_pulse(enemies, Vector2(300, 0), 80.0, 0.9)
	t.check(is_equal_approx(near.hp, 100.0), "heal is capped at max hp")


func _test_targeting_basics() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var far := _enemy(orbit, Vector2(300, 0), 0.0, 10.0)
	var near := _enemy(orbit, Vector2(0, 160), 10.0, 10.0)
	var enemies: Array[Enemy] = [far, near]
	t.check(Combat.pick_target(enemies, 200.0) == near, "only near enemy in short range")
	t.check(Combat.pick_target(enemies, 100.0) == null, "nothing in tiny range")
	t.check(Combat.in_circle(enemies, Vector2(300, 0), 20.0).size() == 1, "circle hits only far enemy")
	near.take_damage(100.0)
	t.check(Combat.pick_target(enemies, 400.0) == far, "dead enemies are not targeted")
	var healer := _enemy(orbit, Vector2(100, 0), 0.0, 10.0, true)
	healer.heal_charge = 0.99
	enemies.append(healer)
	t.check(Combat.pick_target(enemies, 400.0) == far, "charging healer gets no targeting priority")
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
		t.check(Combat.pick_target(enemies, 400.0, mode) == expected[mode], "mode %s picks expected enemy" % mode)
	t.check(Combat.pick_target(enemies, 400.0) == a, "default mode is first")
	t.check(Combat.pick_target(enemies, 250.0, "farthest") == b, "farthest respects attack range")
	t.check(Combat.pick_target(enemies, INF, "farthest") == c, "infinite range reaches everything")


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
	t.check(Combat.pick_target(enemies, 300.0, "first", "big") == big_b, "preferred type picked by mode within range")
	t.check(Combat.pick_target(enemies, 300.0, "first", "any") == leader, "'any' ignores type")
	t.check(Combat.pick_target(enemies, 300.0, "first", "regen") == leader, "falls back to all enemies when preferred type absent")
	t.check(Combat.pick_target(enemies, 150.0, "first", "big") == leader, "preferred type out of range falls back")


func _test_hit_plain_and_splash() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var target := _enemy(orbit, Vector2(300, 0))
	var neighbor := _enemy(orbit, Vector2(330, 0))
	var outsider := _enemy(orbit, Vector2(0, 160))
	var enemies: Array[Enemy] = [target, neighbor, outsider]
	Combat.apply_hit(enemies, target, 10.0, [], ABILITIES)
	t.check(target.hp == 90.0 and neighbor.hp == 100.0, "plain hit damages only target")
	Combat.apply_hit(enemies, target, 10.0, ["splash"], ABILITIES)
	t.check(target.hp == 80.0, "splash hit still deals full damage to target")
	t.check(neighbor.hp == 95.0 and outsider.hp == 100.0, "splash deals ratio damage within radius only")


func _test_slow() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var slowed := _enemy(orbit, Vector2.ZERO, 0.0, 100.0, false, 100.0)
	var normal := _enemy(orbit, Vector2.ZERO, 0.0, 100.0, false, 100.0)
	var enemies: Array[Enemy] = [slowed]
	Combat.apply_hit(enemies, slowed, 1.0, ["slow"], ABILITIES)
	t.check(slowed.is_slowed(), "slow ability applies status")
	slowed.step(0.5, orbit, {})
	normal.step(0.5, orbit, {})
	t.check(is_equal_approx(slowed.traveled, normal.traveled * 0.5), "slowed enemy moves at factor speed")
	slowed.step(0.6, orbit, {})
	t.check(not slowed.is_slowed(), "slow expires after duration")


func _test_poison() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var regen_cfg := {"cooldown": 1.0, "radius": 80.0, "ratio": 0.3}
	var enemy := _enemy(orbit, Vector2.ZERO, 0.0, 100.0, true)
	var enemies: Array[Enemy] = [enemy]
	Combat.apply_hit(enemies, enemy, 10.0, ["poison"], ABILITIES)
	t.check(enemy.is_poisoned(), "poison ability applies status")
	var pulsed := false
	for i in 15:
		pulsed = pulsed or enemy.step(0.1, orbit, regen_cfg)
	t.check(not pulsed, "poison ticks keep resetting regen cooldown")
	t.check(is_equal_approx(enemy.hp, 90.0 - 5.0 * 1.5), "poison deals dps_ratio * hit per second")
	for i in 10:
		enemy.step(0.1, orbit, regen_cfg)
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
	t.check(bullet.step(0.5, none) == null and is_equal_approx(bullet.position.x, 50.0), "bullet flies straight at its speed")
	var dodger := _enemy(orbit, Vector2(100, 40))
	var in_line := _enemy(orbit, Vector2(130, 0))
	var behind := _enemy(orbit, Vector2(140, 0))
	var field: Array[Enemy] = [behind, dodger, in_line]
	var hit := bullet.step(1.0, field)
	t.check(hit == in_line and bullet.is_done, "bullet hits the first enemy on its line, even past one step's length")
	var dead := _enemy(orbit, Vector2(30, 0))
	dead.take_damage(1000.0)
	var lone := Bullet.new(Vector2.ZERO, Vector2(1, 0), 10.0, [], 100.0, 150.0, Color.WHITE)
	var ghosts: Array[Enemy] = [dead]
	t.check(lone.step(1.0, ghosts) == null, "bullet passes through dead enemies")
	t.check(lone.step(1.0, ghosts) == null and lone.is_done, "bullet expires after its max distance")


func _test_aim_lead() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var runner := _enemy(orbit, Vector2.ZERO, 0.0, 100.0, false, 50.0)
	var start := runner.position
	runner.step(0.1, orbit, {})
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
	var enemies: Array[Enemy] = [target]
	var plain := TowerSystem.new()
	plain.update(0.0, build, TOWER, enemies, ABILITIES, func(_e): pass)
	t.check(target.hp == 100.0 and plain.bullets.size() == 1, "plain muzzle fires a bullet instead of hitting instantly")
	for i in 20:
		plain.update(0.1, build, TOWER, enemies, ABILITIES, func(_e): pass)
	t.check(target.hp < 100.0, "bullet reaches a target standing still")
	t.check(plain.bullets_fired > 0 and plain.bullets_hit > 0 and plain.bullets_hit <= plain.bullets_fired, "tower counts bullets fired and hit")
	var laser_target := _enemy(orbit, Vector2(0, 150))
	var laser_enemies: Array[Enemy] = [laser_target]
	var laser := TowerSystem.new()
	laser.update(0.0, TowerBuild.with_ability(build, 0, "laser", muzzle_cfg), TOWER, laser_enemies, ABILITIES, func(_e): pass)
	t.check(is_equal_approx(laser_target.hp, 100.0 - 10.0 * 0.5) and laser.bullets.is_empty(), "laser hits instantly with its damage trade-off")


func _test_elite_enemy() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var cfg := {"hp": 100.0, "speed": 50.0, "radius": 8.0, "color": "#ffffff", "xp": 2}
	var elite_cfg := {"hp_mult": 5.0, "radius_mult": 1.5, "speed_mult": 0.8, "xp_mult": 4}
	var elite := Enemy.new("normal", cfg, orbit, elite_cfg)
	t.check(elite.is_elite and elite.max_hp == 500.0, "elite multiplies base hp")
	t.check(elite.radius == 12.0 and elite.speed == 40.0 and elite.xp == 8, "elite scales radius, speed and xp")
	t.check(not Enemy.new("normal", cfg, orbit).is_elite, "enemies are not elite by default")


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
