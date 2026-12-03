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
	await _test_spin_key(game)
	await _test_skip_key(game)
	await _test_debug_keys(game)
	_test_fusion(game)
	_test_tower_list_scrolls(game)
	await _test_stats_panel(game)
	_test_effects_from_events(game)
	_test_restart(game)
	game.queue_free()


func _test_starts(game: Node) -> void:
	t.check(game.stage_run != null and not game.stage_run.is_over(), "scene starts a stage run")
	t.check(game.stage_run.tower_count() == 1, "base config starts with the starting gun tower")


func _test_pause(game: Node) -> void:
	game.toggle_pause()
	var paused_time: float = game.stage_run.run_time
	game._process(1.0)
	t.check(game.is_paused and game.stage_run.run_time == paused_time, "paused scene does not advance the run")
	game.stage_run.harvest.gold = 100.0
	game.spin()
	t.check(not game.stage_run.last_spin.is_empty(), "the slot machine works while paused")
	game.toggle_pause()
	game._process(0.1)
	t.check(not game.is_paused and game.stage_run.run_time > paused_time, "resumed scene advances the run")


func _test_spin_key(game: Node) -> void:
	var r: StageRun = game.stage_run
	r.cfg = r.cfg.merged({"slot": r.cfg.slot.merged({"max_towers": 99}, true)}, true)  # earlier spins may have filled the slots
	game.stage_run.harvest.gold = 1000.0
	await _press(KEY_S)
	t.check(not game.stage_run.last_spin.is_empty() and game.stage_run.harvest.gold < 1000.0, "S spins the slot machine")


func _test_skip_key(game: Node) -> void:
	var r: StageRun = game.stage_run
	await _press(KEY_N)
	t.check(r.segment == 0, "N does nothing while the segment can't be skipped")
	r._spawn_queue.clear()
	for i in r.swarm.size():
		r.swarm.enemy_at(i).take_damage(1e9)
	r.step(0.001, Vector2(99999, 99999))
	await _press(KEY_N)
	t.check(r.segment == 1, "N skips to the next segment once the orbit is clear")
	t.check(game.is_paused, "the game pauses itself before the next segment")
	game.toggle_pause()


## Debug keys: [ / ] move to the previous / next segment, G adds gold, K kills every enemy.
func _test_debug_keys(game: Node) -> void:
	var r: StageRun = game.stage_run
	r.cfg = r.cfg.merged({"orbit_cap": 100000}, true)  # every jump spawns each spawner's first enemies at once
	var start := r.segment
	await _press(KEY_BRACKETRIGHT)
	t.check(r.segment == start + 1 and r.segment_time < 1.0, "] jumps to the next segment, from its start")
	await _press(KEY_BRACKETLEFT)
	t.check(r.segment == start, "[ jumps back to the previous segment")
	r.jump_to_segment(0)
	await _press(KEY_BRACKETLEFT)
	t.check(r.segment == 0, "[ stays on the first segment")
	r.jump_to_segment(r.plan.size() - 1)
	await _press(KEY_BRACKETRIGHT)
	t.check(r.segment == r.plan.size() - 1, "] stays on the last segment")
	r.jump_to_segment(start)
	var gold: float = r.harvest.gold
	await _press(KEY_G)
	t.check(is_equal_approx(r.harvest.gold, gold + 100.0), "G adds 100 gold")
	r.step(1.0, Vector2(99999, 99999))
	t.check(r.swarm.size() > 0, "enemies are on the orbit before K")
	await _press(KEY_K)
	t.check(range(r.swarm.size()).all(func(i): return r.swarm.enemy_at(i).is_dead()), "K kills every enemy on screen")


func _test_fusion(game: Node) -> void:
	var r: StageRun = game.stage_run
	var before := r.tower_count()
	r._grant_towers(["gun"])
	game.fuse(r.tower_count() - 1, 0)
	t.check(r.tower_count() == before and int(r.loadout.build.muzzles[0].level) == 2, "the scene fuses towers")


func _test_tower_list_scrolls(game: Node) -> void:
	var scroll: ScrollContainer = game._hud.tower_scroll
	t.check(scroll != null and scroll.position.y + scroll.size.y <= 720.0, "the tower list scrolls inside the screen")
	t.check(scroll.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED, "the tower list only scrolls vertically")


## T (or the HUD button) opens the per-tower stats popup, also while paused; it lists every tower with
## its targeting buttons.
func _test_stats_panel(game: Node) -> void:
	var panel: Control = game._hud.stats_panel
	t.check(not panel.visible, "the tower stats popup starts closed")
	await _press(KEY_T)
	t.check(panel.visible, "T opens the tower stats popup")
	game.toggle_pause()
	game._process(0.1)
	t.check(panel.visible and panel.row_count() == game.stage_run.tower_count(), "it stays open while paused and lists every tower")
	t.check(panel.has_targeting_buttons(), "targeting and preference are set from the popup")
	game.toggle_pause()
	await _press(KEY_T)
	t.check(not panel.visible, "T closes it again")


func _test_effects_from_events(game: Node) -> void:
	game.effects.clear()
	var r: StageRun = game.stage_run
	r.loadout = r.loadout.merged({"build": TowerBuild.with_tower(r.loadout.build, "crusher", r.cfg.slot.towers.crusher, r.cfg.muzzle), "tower_ready": true}, true)
	var enemy := EnemyFactory.create("normal", r.cfg.enemies.normal, r.orbit)
	enemy.t = PI / 2.0
	enemy.speed = 0.0
	enemy.hp = 1.0  # worn down: its orbit stays at the inner floor
	enemy.orbit_scale = 0.25  # inside the crusher's reach
	r.swarm.add(enemy)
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
