extends RefCounted
## Enemy layer: per-enemy shader data and instance bookkeeping (pixels are not checked headless).

const EnemyLayer := preload("res://scripts/game/enemy_layer.gd")

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	_test_encode()
	_test_sync_counts()


func _enemy(orbit: Orbit, hp_ratio := 1.0) -> Enemy:
	var enemy := Enemy.new("normal", {"hp": 100.0, "speed": 0.0, "radius": 8.0, "color": "#ffffff"}, orbit)
	enemy.hp = 100.0 * hp_ratio
	return enemy


func _test_encode() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var plain := EnemyLayer.custom_data(_enemy(orbit))
	t.check(plain.r == 1.0 and plain.g == 0.0 and plain.b == 0.0, "full-hp plain enemy: hp 1, no flags, no heal charge")
	var hurt := _enemy(orbit, 0.25)
	hurt.apply_slow(1.0, 0.5)
	hurt.apply_poison(1.0, 1.0)
	hurt.is_elite = true
	hurt.heal_charge = 0.4
	var data := EnemyLayer.custom_data(hurt)
	t.check(is_equal_approx(data.r, 0.25), "hp ratio in r")
	t.check(int(data.g) == EnemyLayer.FLAG_SLOWED | EnemyLayer.FLAG_POISONED | EnemyLayer.FLAG_ELITE, "status flags in g")
	t.check(is_equal_approx(data.b, 0.4), "heal charge in b")
	var transform := EnemyLayer.instance_transform(hurt)
	t.check(transform.origin == hurt.position and is_equal_approx(transform.get_scale().x, hurt.radius), "instance sits on the enemy, scaled by its radius")


func _test_sync_counts() -> void:
	var orbit := Orbit.new(300.0, 160.0)
	var layer := EnemyLayer.new()
	var enemies: Array[Enemy] = []
	for i in 5:
		enemies.append(_enemy(orbit))
	layer.sync(enemies)
	t.check(layer.multimesh.visible_instance_count == 5 and layer.multimesh.instance_count >= 5, "sync shows one instance per enemy")
	enemies.resize(2)
	layer.sync(enemies)
	t.check(layer.multimesh.visible_instance_count == 2, "sync hides instances of removed enemies")
	var capacity := layer.multimesh.instance_count
	enemies.resize(0)
	for i in capacity + 3:
		enemies.append(_enemy(orbit))
	layer.sync(enemies)
	t.check(layer.multimesh.instance_count >= capacity + 3, "capacity grows when needed")
	layer.free()
