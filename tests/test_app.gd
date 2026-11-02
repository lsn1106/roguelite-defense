extends RefCounted
## App flow: 성도 screen -> run with purchased nodes applied -> harvest saved -> back to 성도.

const SAVE_PATH := "user://test_app_save.json"

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	if t.root.get_node_or_null("Config") == null:
		var config_node: Node = load("res://scripts/autoload/config.gd").new()
		config_node.name = "Config"
		t.root.add_child(config_node)
	var seeded := MetaState.initial().merged({"shards": 1000}, true)
	SaveStore.save_meta(SAVE_PATH, seeded)
	var app: Node = load("res://scenes/app.tscn").instantiate()
	app.save_path = SAVE_PATH
	t.root.add_child(app)
	await t.process_frame
	t.check(app.meta.shards == 1000 and not app.tree.is_empty(), "app loads the save and the tree")
	t.check(app.game == null and app.is_meta_screen_visible(), "app starts on the 성도 screen")
	var price := MetaTree.cost(MetaTree.node(app.tree, "hero_power"), 0)
	app.buy("hero_power")
	t.check(MetaState.level(app.meta, "hero_power") == 1 and SaveStore.load_meta(SAVE_PATH).levels.has("hero_power"), "buying is saved")
	app.buy("no_such_node")
	t.check(app.meta.levels.size() == 1, "invalid purchase is ignored")
	app.launch(0)
	await t.process_frame
	t.check(app.game != null and app.game.is_meta_run and not app.is_meta_screen_visible(), "launch starts a meta run")
	t.check(app.game.stage_run.cfg.hero.damage > float(Config.data.hero.damage), "purchased nodes apply to the run")
	t.check(app.game.stage_index == 0, "launch plays the requested stage")
	app.launch(2)
	t.check(app.game.stage_index == 0, "a second launch while running is ignored")
	var r: StageRun = app.game.stage_run
	r.harvest.shards = 37.9
	for i in int(r.cfg.orbit_cap):  # flood the orbit: the next frame overflows and ends the run
		r.swarm.add(EnemyFactory.create("normal", r.cfg.enemies.normal, r.orbit))
	app.game._process(0.01)
	t.check(app.meta.runs == 1 and app.meta.shards == 1000 - price + 37, "run harvest is banked")
	t.check(int(SaveStore.load_meta(SAVE_PATH).runs) == 1, "harvest is saved immediately")
	await _press(KEY_ENTER)
	t.check(app.game == null and app.is_meta_screen_visible(), "Enter on the result returns to the 성도 without relaunching")
	app.launch(1)
	await t.process_frame
	t.check(app.game == null, "locked stage cannot be launched")
	app.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


## Sends a real key press through the input pipeline (both the game and the 성도 screen listen for Enter).
func _press(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	Input.parse_input_event(event)
	await t.process_frame
	await t.process_frame
