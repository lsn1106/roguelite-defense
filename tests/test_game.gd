extends RefCounted
## Integration: boots the main scene and drives a run through its public methods.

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
	game.cursor_override = Vector2(0, 170)
	_test_initial_state(game)
	_test_tower_install(game)
	_test_pause(game)
	_test_targeting(game)
	_test_muzzle_unlock(game)
	_test_ability_card_flow(game)
	_test_elite_chest_flow(game)
	game.start_run()
	_test_bot_run(game)
	game.queue_free()


func _test_initial_state(game: Node) -> void:
	t.check(game.state == game.State.PLAYING, "run starts playing without a card pick")
	t.check(game.run.build.muzzles.size() == 1, "hero's base tower starts with one muzzle")
	t.check(game.run.build.type == game.cfg.hero.tower, "base tower type comes from hero")
	t.check(not game.run.tower_ready, "tower is not installed at the start")


func _test_tower_install(game: Node) -> void:
	var target := Enemy.new("normal", game.cfg.enemies.normal, game.orbit)
	target.t = PI / 2.0  # minor-axis point, inside tower range
	target.position = game.orbit.point_at(target.t)
	game.enemies.append(target)
	game.cursor_override = Vector2(99999, 99999)
	var full_hp: float = target.hp
	for i in 10:
		game._step(0.1)
	t.check(target.hp == full_hp and game.towers.bullets.is_empty(), "tower does not fire before installation")
	t.check(game.tower_install_time_left() > 0.0, "install countdown is positive before installation")
	var install := int(game.cfg.tower_install_segment)
	game._start_segment(install - 1)
	t.check(not game.run.tower_ready, "tower still absent one segment early")
	game._start_segment(install)
	t.check(game.run.tower_ready, "tower installs at its segment")
	t.check(game.tower_install_time_left() == 0.0, "countdown is zero once installed")
	for i in 10:
		game._step(0.1)
	t.check(not game.towers.bullets.is_empty() or target.hp < full_hp, "installed tower fires")
	game.enemies.clear()
	game._start_segment(0)
	game.cursor_override = Vector2(0, 170)


func _test_pause(game: Node) -> void:
	game.toggle_pause()
	t.check(game.state == game.State.PAUSED, "toggle_pause pauses")
	var paused_time: float = game.run_time
	game._step(1.0)
	t.check(game.run_time == paused_time, "_step is a no-op while paused")
	game.toggle_pause()
	t.check(game.state == game.State.PLAYING, "toggle_pause resumes")


func _test_targeting(game: Node) -> void:
	var before: Dictionary = game.run.build
	game.cycle_targeting(0, 1)
	t.check(game.run.build.muzzles[0].targeting == Targeting.next(before.muzzles[0].targeting), "cycle_targeting advances muzzle mode")
	t.check(before.muzzles[0].targeting == "first", "cycle_targeting does not mutate previous build")
	game.cycle_targeting(0, -1)
	t.check(game.run.build.muzzles[0].targeting == "first", "cycle_targeting can go back")
	var types: Array = game.prefer_options()
	t.check(types[0] == TowerBuild.ANY_TYPE and types.size() == game.cfg.enemies.size() + 1, "prefer options are any + enemy types")
	game.cycle_prefer(0, 1)
	t.check(game.run.build.muzzles[0].prefer == types[1], "cycle_prefer advances")
	game.cycle_prefer(0, -1)
	game.cycle_prefer(0, -1)
	t.check(game.run.build.muzzles[0].prefer == types.back(), "cycle_prefer wraps backwards")
	game.cycle_prefer(0, 1)
	game.cycle_targeting(9, 1)
	game.cycle_prefer(9, 1)
	t.check(game.run.build.muzzles.size() == 1, "out-of-range muzzle index is ignored")


func _test_muzzle_unlock(game: Node) -> void:
	var unlocks: Array = game.cfg.muzzle.unlock_levels
	game.progress = game.progress.merged({"level": int(unlocks[0])}, true)
	game._sync_muzzles()
	t.check(game.run.build.muzzles.size() == 2, "reaching an unlock level adds a muzzle automatically")
	game._sync_muzzles()
	t.check(game.run.build.muzzles.size() == 2, "sync is idempotent")


func _test_ability_card_flow(game: Node) -> void:
	game._present_offer([{"kind": "ability", "key": "poison"}])
	game.choose_card(0)
	t.check(game.state == game.State.PICKING_MUZZLE, "ability card with several eligible muzzles asks for one")
	game.choose_muzzle(1)
	t.check(game.run.build.muzzles[1].abilities == ["poison"], "ability lands on chosen muzzle")
	game._present_offer([{"kind": "ability", "key": "poison"}])
	game.choose_card(0)
	t.check(game.run.build.muzzles[0].abilities == ["poison"], "single eligible muzzle is chosen automatically")
	t.check(game.state == game.State.PLAYING, "auto-assigned ability resumes play")
	t.check(int(game.run.picks.get("ability:poison", 0)) == 2, "picked cards are counted")


func _test_elite_chest_flow(game: Node) -> void:
	var elite := Enemy.new("normal", game.cfg.enemies.normal, game.orbit, game.cfg.elite)
	elite.position = Vector2(game.cfg.orbit.a, 0)
	elite.hp = 0.0
	game.enemies.append(elite)
	game._remove_dead()
	t.check(game.chests.chests.size() == 1, "killing an elite drops a chest")
	var chest: Chest = game.chests.chests[0]
	t.check(chest.position.length() > float(game.cfg.orbit.a), "chest lands outside the orbit")
	var picks_before := _total_picks(game.run.picks)
	game.cursor_override = chest.position
	for i in 200:
		game._update_cursor(0.1)
		if game.chests.chests.is_empty():
			break
	t.check(game.chests.chests.is_empty(), "player attack breaks the chest")
	t.check(_total_picks(game.run.picks) - picks_before == chest.reward_count, "chest grants all its cards at once")
	game.cursor_override = Vector2(0, 170)


func _total_picks(picks: Dictionary) -> int:
	var total := 0
	for id in picks:
		total += picks[id]
	return total


func _test_bot_run(game: Node) -> void:
	var guard := 0
	while game.state != game.State.ENDED and guard < 200000:
		match game.state:
			game.State.PICKING:
				game.choose_card(0)
			game.State.PICKING_MUZZLE:
				game.choose_muzzle(game.eligible_muzzles_for_pending()[0])
			_:
				game._step(0.1)
		guard += 1
	t.check(game.last_result in ["win", "lose"], "bot run reaches win or lose")
	t.check(game.progress.level > 0, "kills grant xp and level-ups")
	var ended_segment: int = game.segment
	game._step(30.0)
	t.check(game.segment == ended_segment, "_step is a no-op after the run ends")
	print("smoke run: result=%s segment=%d level=%d enemies=%d" % [game.last_result, game.segment, game.progress.level, game.enemies.size()])
