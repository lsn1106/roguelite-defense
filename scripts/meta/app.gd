extends Node
## App flow: 성도 (meta screen) -> stage run -> harvest banked and saved -> 성도.
## Owns the save file; the game scene knows nothing about saving.

const GAME_SCENE := preload("res://scenes/main.tscn")
const MetaScreen := preload("res://scripts/meta/meta_screen.gd")
const TREE_PATH := "res://data/meta_tree.json"
const RESET_CONFIRM_SECONDS := 3.0
const DEBUG_SHARDS := 100

var save_path := "user://save.json"  # tests point this elsewhere before adding the node
var tree: Dictionary = {}
var meta: Dictionary = {}
var game: Node = null
var _screen: Control
var _reset_armed_until := -1.0  # seconds (engine ticks) until which a second reset press confirms


func _ready() -> void:
	tree = MetaTree.load_tree(TREE_PATH)
	meta = SaveStore.load_meta(save_path)
	var layer := CanvasLayer.new()
	add_child(layer)
	_screen = MetaScreen.new()
	layer.add_child(_screen)
	_screen.buy_requested.connect(buy)
	_screen.launch_requested.connect(launch)
	_screen.reset_requested.connect(request_reset)
	_screen.debug_shards_requested.connect(add_debug_shards)
	_screen.refresh(meta, tree, Config.data.stages)


func is_meta_screen_visible() -> bool:
	return _screen.visible


func buy(node_id: String) -> void:
	if not MetaTree.can_buy(meta, tree, node_id):
		return
	meta = MetaTree.buy(meta, tree, node_id)
	_save()
	_screen.refresh(meta, tree, Config.data.stages)


## Debug builds: adds DEBUG_SHARDS shards (testing purchases), saved.
func add_debug_shards() -> void:
	meta = meta.merged({"shards": int(meta.shards) + DEBUG_SHARDS}, true)
	_save()
	_screen.refresh(meta, tree, Config.data.stages)


## Wipes all progress (shards, nodes, clears) to start testing from scratch. The first press only arms it;
## a second press within RESET_CONFIRM_SECONDS confirms. Ignored during a run.
func request_reset() -> void:
	if game != null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now > _reset_armed_until:
		_reset_armed_until = now + RESET_CONFIRM_SECONDS
		_screen.show_reset_armed(true)
		get_tree().create_timer(RESET_CONFIRM_SECONDS).timeout.connect(_disarm_reset_if_expired)
		return
	_reset_armed_until = -1.0
	meta = MetaState.initial()
	_save()
	_screen.show_reset_armed(false)
	_screen.refresh(meta, tree, Config.data.stages)


## Starts `stage` if no run is active and the stage is unlocked.
func launch(stage: int) -> void:
	if game != null or tree.is_empty():
		return
	if stage < 0 or stage >= MetaState.unlocked_stages(meta, _stage_count()):
		return
	game = GAME_SCENE.instantiate()
	game.is_meta_run = true
	game.stage_index = stage
	game.meta_tree = tree
	game.meta = meta
	game.run_ended.connect(_on_run_ended)
	game.exit_requested.connect(_on_exit_requested)
	_screen.hide()
	add_child(game)


func _on_run_ended(summary: Dictionary) -> void:
	meta = MetaState.after_run(meta, summary)
	_save()


func _on_exit_requested() -> void:
	game.queue_free()
	game = null
	Engine.time_scale = 1.0
	_screen.refresh(meta, tree, Config.data.stages)
	_screen.show()


func _disarm_reset_if_expired() -> void:
	if Time.get_ticks_msec() / 1000.0 >= _reset_armed_until:
		_screen.show_reset_armed(false)


func _stage_count() -> int:
	return Config.data.stages.size()


func _save() -> void:
	if not SaveStore.save_meta(save_path, meta):
		_screen.show_error("저장 실패 — 진행이 기록되지 않았을 수 있습니다")
