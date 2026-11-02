extends RefCounted
## Scene adapter: boots the main scene and checks input, pause and event wiring. Rules are covered
## through StageRun in test_stage_run.gd.

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	if t.root.get_node_or_null("Config") == null:
		var config_node: Node = load("res://scripts/autoload/config.gd").new()
		config_node.name = "Config"
		t.root.add_child(config_node)
	var game: Node = load("res://scenes/main.tscn").instantiate()
	game.logging_enabled = false
	t.root.add_child(game)
	await t.process_frame
	game.cursor_override = Vector2(99999, 99999)
	_test_starts(game)
	_test_pause(game)
	await _test_install_key(game)
	_test_effects_from_events(game)
	_test_restart(game)
	game.queue_free()


func _test_starts(game: Node) -> void:
	t.check(game.stage_run != null and not game.stage_run.is_over(), "scene starts a stage run")
	t.check(game.stage_run.loadout.build.muzzles.is_empty(), "base config starts without a tower")


func _test_pause(game: Node) -> void:
	game.toggle_pause()
	var paused_time: float = game.stage_run.run_time
	game._process(1.0)
	t.check(game.is_paused and game.stage_run.run_time == paused_time, "paused scene does not advance the run")
	game.toggle_pause()
	game._process(0.1)
	t.check(not game.is_paused and game.stage_run.run_time > paused_time, "resumed scene advances the run")


func _test_install_key(game: Node) -> void:
	game.stage_run.harvest.gold = 1000.0
	await _press(KEY_B)
	t.check(game.stage_run.loadout.tower_ready, "B installs the tower")


func _test_effects_from_events(game: Node) -> void:
	game.effects.clear()
	game.cursor_override = Vector2(0, 170)
	var enemy := EnemyFactory.create("normal", game.stage_run.cfg.enemies.normal, game.stage_run.orbit)
	enemy.t = PI / 2.0
	enemy.position = game.stage_run.orbit.point_at(enemy.t)
	game.stage_run.swarm.add(enemy)
	game._process(0.6)
	t.check(game.effects.any(func(e): return e.kind == "ring" and e.has("ttl")), "run effects reach the view with a lifetime")
	game.cursor_override = Vector2(99999, 99999)


func _test_restart(game: Node) -> void:
	var before: StageRun = game.stage_run
	game.start_run()
	t.check(game.stage_run != before and game.stage_run.run_time == 0.0 and game.effects.is_empty(), "start_run begins a fresh run")


func _press(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	Input.parse_input_event(event)
	await t.process_frame
	await t.process_frame
