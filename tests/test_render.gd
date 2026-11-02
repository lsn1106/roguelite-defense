extends RefCounted
## Enemy layer: per-enemy instance data (filled natively by SwarmCore.render_buffer) and instance
## bookkeeping (pixels are not checked headless).

const EnemyLayer := preload("res://scripts/game/enemy_layer.gd")

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	_test_encode()
	_test_sync_counts()


func _enemy(orbit: Orbit, hp_ratio := 1.0) -> Enemy:
	var enemy := EnemyFactory.create("normal", {"hp": 100.0, "speed": 0.0, "radius": 8.0, "color": "#ff8000"}, orbit)
	enemy.hp = 100.0 * hp_ratio
	return enemy


func _swarm(count: int) -> EnemySwarm:
	var orbit := Orbit.new(300.0, 160.0)
	var swarm := EnemySwarm.new(orbit)
	for i in count:
		swarm.add(_enemy(orbit))
	return swarm


func _test_encode() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var swarm := EnemySwarm.new(orbit)
	swarm.add(_enemy(orbit))
	var hurt := _enemy(orbit, 0.25)
	hurt.position = Vector2(12.0, -34.0)
	hurt.apply_slow(1.0, 0.5)
	hurt.apply_poison(1.0, 1.0)
	hurt.is_elite = true
	hurt.heal_charge = 0.4
	swarm.add(hurt)
	var buffer := swarm.render_buffer(3)
	var s := EnemyLayer.STRIDE
	t.check(buffer.size() == 3 * s, "buffer holds `capacity` instances")
	t.check(buffer[12] == 1.0 and buffer[13] == 0.0 and buffer[14] == 0.0, "full-hp plain enemy: hp 1, no flags, no heal charge")
	t.check(is_equal_approx(buffer[s + 12], 0.25), "hp ratio in custom r")
	t.check(int(buffer[s + 13]) == EnemyLayer.FLAG_SLOWED | EnemyLayer.FLAG_POISONED | EnemyLayer.FLAG_ELITE, "status flags in custom g")
	t.check(is_equal_approx(buffer[s + 14], 0.4), "heal charge in custom b")
	var transform := [buffer[s], buffer[s + 1], buffer[s + 2], buffer[s + 3], buffer[s + 4], buffer[s + 5], buffer[s + 6], buffer[s + 7]]
	t.check(transform == [8.0, 0.0, 0.0, 12.0, 0.0, 8.0, 0.0, -34.0], "instance sits on the enemy, scaled by its radius")
	var color := Color(buffer[s + 8], buffer[s + 9], buffer[s + 10], buffer[s + 11])
	t.check(color.is_equal_approx(Color.html("#ff8000")), "instance color is the enemy color")
	t.check(buffer.slice(2 * s).count(0.0) == s, "slots past the enemies stay zeroed")


func _test_sync_counts() -> void:
	var layer := EnemyLayer.new()
	layer.sync(_swarm(5))
	t.check(layer.multimesh.visible_instance_count == 5 and layer.multimesh.instance_count >= 5, "sync shows one instance per enemy")
	layer.sync(_swarm(2))
	t.check(layer.multimesh.visible_instance_count == 2, "sync hides instances of removed enemies")
	var capacity := layer.multimesh.instance_count
	layer.sync(_swarm(capacity + 3))
	t.check(layer.multimesh.instance_count >= capacity + 3, "capacity grows when needed")
	layer.free()
