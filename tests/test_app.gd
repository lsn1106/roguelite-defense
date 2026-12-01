extends RefCounted
## App flow: 성도 screen -> run with purchased nodes applied -> harvest saved -> back to 성도.

const SAVE_PATH := "user://test_app_save.json"
const TREE_PATH := "user://test_app_tree.json"
const FIXTURE_TREE := "res://tests/fixtures/meta_tree.json"

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	if t.root.get_node_or_null("Config") == null:
		var config_node: Node = load("res://scripts/autoload/config.gd").new()
		config_node.name = "Config"
		t.root.add_child(config_node)
	var seeded := MetaState.initial().merged({"shards": 1000}, true)
	SaveStore.save_meta(SAVE_PATH, seeded)
	MetaTreeEdit.save(TREE_PATH, MetaTree.load_tree(FIXTURE_TREE))  # fixed tree: data/meta_tree.json is edited freely
	var app: Node = load("res://scenes/app.tscn").instantiate()
	app.save_path = SAVE_PATH
	app.tree_path = TREE_PATH
	t.root.add_child(app)
	await t.process_frame
	t.check(app.meta.shards == 1000 and not app.tree.is_empty(), "app loads the save and the tree")
	t.check(app.game == null and app.is_meta_screen_visible(), "app starts on the 성도 screen")
	var price := MetaTree.cost(app.tree, "start_gold_1")
	app.press_node("start_gold_1")
	t.check(MetaState.level(app.meta, "start_gold_1") == 1 and SaveStore.load_meta(SAVE_PATH).levels.has("start_gold_1"), "pressing an open node buys it, saved")
	app.press_node("start_gold_1")
	t.check(app.meta.shards == 1000 and not SaveStore.load_meta(SAVE_PATH).levels.has("start_gold_1"), "pressing an owned node again refunds it, saved")
	app.press_node("start_gold_1")
	app.press_node("no_such_node")
	t.check(app.meta.levels.size() == 1, "invalid purchase is ignored")
	_test_reveal(app)
	_test_edit_mode(app)
	app.meta = app.meta.merged({"first_kills": ["elite"]}, true)
	app.launch(0)
	await t.process_frame
	t.check(app.game != null and app.game.is_meta_run and not app.is_meta_screen_visible(), "launch starts a meta run")
	t.check(int(app.game.stage_run.cfg.gold.start) > int(Config.data.gold.start), "purchased nodes apply to the run")
	t.check(app.game.stage_index == 0, "launch plays the requested stage")
	app.launch(2)
	t.check(app.game.stage_index == 0, "a second launch while running is ignored")
	var r: StageRun = app.game.stage_run
	r.harvest.on_kill(EnemyFactory.create("elite", r.cfg.enemies.elite, r.orbit))
	t.check(r.harvest.shards == 0.0, "a meta run knows the shard firsts earlier runs got")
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
	await _test_reset(app)
	await _test_forfeit(app)
	app.add_debug_shards()
	t.check(int(app.meta.shards) == 100 and int(SaveStore.load_meta(SAVE_PATH).shards) == 100, "the debug button adds 100 shards, saved")
	app.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TREE_PATH))


## The 성도 shows owned nodes and their neighbours; the reveal toggle shows every node.
func _test_reveal(app: Node) -> void:
	var screen: Control = app._screen
	var shown: Array = screen.shown_node_ids()
	t.check(shown.has("root") and shown.has("missile_unlock") and shown.has("start_gold_2"), "owned nodes and their neighbours are shown")
	t.check(not shown.has("tower_slots_2"), "nodes further out stay hidden")
	screen.toggle_reveal()
	t.check(screen.shown_node_ids().size() == app.tree.nodes.size(), "the reveal toggle shows every node")
	screen.toggle_reveal()
	t.check(not screen.shown_node_ids().has("tower_slots_2"), "and toggles back")


## Debug edit mode: every node shows, presses edit the tree instead of buying, and saving writes the json.
func _test_edit_mode(app: Node) -> void:
	var screen: Control = app._screen
	var meta_before: Dictionary = app.meta
	screen.toggle_edit()
	t.check(screen.is_editing() and screen.shown_node_ids().size() == app.tree.nodes.size(), "edit mode shows every node")
	var gold := MetaTreeEdit.cell(MetaTree.node(app.tree, "start_gold_1"))
	screen.edit_press(gold, false, false)
	t.check(screen.selected_id() == "start_gold_1" and app.meta == meta_before, "pressing a node selects it without buying")
	var empty := Vector2i(0, 3)
	screen.edit_release(empty)
	t.check(MetaTreeEdit.cell(MetaTree.node(app.tree, "start_gold_1")) == empty, "dragging a node to an empty cell moves it")
	screen.edit_press(MetaTreeEdit.cell(MetaTree.node(app.tree, "slower_unlock")), true, false)
	t.check(MetaTree.neighbors(app.tree, "start_gold_1").has("slower_unlock"), "shift-pressing another node links it to the selected one")
	screen.edit_press(Vector2i(1, 3), false, true)
	var added: String = screen.selected_id()
	t.check(not MetaTree.node(app.tree, added).is_empty(), "double-pressing an empty cell adds a node and selects it")
	screen.apply_fields({"name": "테스트", "desc": "설명", "cost": 9, "effect": {"op": "add", "paths": ["gold.start"], "value": 1}})
	t.check(MetaTree.node(app.tree, added).name == "테스트" and MetaTree.cost(app.tree, added) == 9, "the panel's fields apply to the selected node")
	screen.apply_fields({"effect": {"op": "add", "paths": ["no.such.path"], "value": 1}})
	t.check(MetaTree.node(app.tree, added).effect.paths == ["gold.start"], "an effect aimed at a missing config path is refused")
	screen._unhandled_input(_key(KEY_BACKSPACE, false))
	t.check(not MetaTree.node(app.tree, added).is_empty(), "plain Backspace does not delete")
	screen._unhandled_input(_key(KEY_BACKSPACE, true))
	t.check(MetaTree.node(app.tree, added).is_empty() and screen.selected_id() == "", "Cmd+Backspace removes the selected node")
	app.save_tree()
	var saved := MetaTree.load_tree(TREE_PATH)
	t.check(MetaTree.neighbors(saved, "start_gold_1").has("slower_unlock") and MetaTreeEdit.cell(MetaTree.node(saved, "start_gold_1")) == empty, "saving writes the edited tree")
	screen.toggle_edit()
	t.check(not screen.is_editing() and not screen.shown_node_ids().has("orbit_room_3"), "leaving edit mode hides far nodes again")


## Reset asks for a second press, then wipes progress to a fresh save (testing from scratch).
func _test_reset(app: Node) -> void:
	app.request_reset()
	t.check(app.meta.runs == 1, "first reset press only asks for confirmation")
	app.request_reset()
	t.check(app.meta == MetaState.initial(), "second press resets progress")
	var saved := SaveStore.load_meta(SAVE_PATH)
	t.check(int(saved.shards) == 0 and int(saved.runs) == 0 and saved.levels.is_empty() and saved.stage_clears.is_empty(), "reset is saved")
	app.request_reset()
	await t.create_timer(app.RESET_CONFIRM_SECONDS + 0.1).timeout
	app.meta = app.meta.merged({"runs": 5}, true)
	app.request_reset()
	t.check(app.meta.runs == 5, "confirmation expires after a few seconds")


## Forfeit asks for a second press, then ends the run (its harvest banked) and returns to the 성도.
func _test_forfeit(app: Node) -> void:
	app.meta = MetaState.initial()
	app.launch(0)
	await t.process_frame
	app.game.stage_run.harvest.shards = 20.0
	app.game.request_forfeit()
	t.check(app.game != null and not app.game.stage_run.is_over(), "first forfeit press only asks for confirmation")
	app.game.request_forfeit()
	t.check(app.game == null and app.is_meta_screen_visible(), "second press forfeits back to the 성도")
	t.check(int(app.meta.runs) == 1 and int(app.meta.shards) == 20, "a forfeited run is banked like a loss")
	app.meta = MetaState.initial()


## Sends a real key press through the input pipeline (both the game and the 성도 screen listen for Enter).
func _press(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	Input.parse_input_event(event)
	await t.process_frame
	await t.process_frame


func _key(keycode: Key, is_meta: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.meta_pressed = is_meta
	event.pressed = true
	return event
