extends Node
## App flow: 성도 (meta screen) -> stage run -> harvest banked and saved -> 성도.
## Owns the save file; the game scene knows nothing about saving.

const GAME_SCENE := preload("res://scenes/main.tscn")
const MetaScreen := preload("res://scripts/meta/meta_screen.gd")
const TREE_PATH := "res://data/meta_tree.json"
const RESET_CONFIRM_SECONDS := 3.0
const DEBUG_SHARDS := 100

var save_path := "user://save.json"  # tests point this elsewhere before adding the node
var tree_path := TREE_PATH  # the 성도 tree; edit mode saves back here
var tree: Dictionary = {}
var meta: Dictionary = {}
var game: Node = null
var _screen: Control
var _reset_armed_until := -1.0  # seconds (engine ticks) until which a second reset press confirms


func _ready() -> void:
	tree = MetaTree.load_tree(tree_path)
	meta = SaveStore.load_meta(save_path)
	var layer := CanvasLayer.new()
	add_child(layer)
	_screen = MetaScreen.new()
	layer.add_child(_screen)
	_screen.node_pressed.connect(press_node)
	_screen.launch_requested.connect(launch)
	_screen.reset_requested.connect(request_reset)
	_screen.debug_shards_requested.connect(add_debug_shards)
	_screen.tree_edited.connect(edit_tree)
	_screen.tree_save_requested.connect(save_tree)
	_screen.refresh(meta, tree, Config.data.stages)


func is_meta_screen_visible() -> bool:
	return _screen.visible


## Prototype: pressing an open node buys it, pressing an owned node again refunds it.
func press_node(node_id: String) -> void:
	if MetaTree.can_buy(meta, tree, node_id):
		meta = MetaTree.buy(meta, tree, node_id)
	elif MetaTree.can_refund(meta, tree, node_id):
		meta = MetaTree.refund(meta, tree, node_id)
	else:
		return
	_save()
	_screen.refresh(meta, tree, Config.data.stages)


## Edit mode: takes the edited tree (runs use it right away; saved only on save_tree).
func edit_tree(edited: Dictionary) -> void:
	tree = edited
	_screen.refresh(meta, tree, Config.data.stages)


## Edit mode: writes the tree back to its json.
func save_tree() -> void:
	if not MetaTreeEdit.save(tree_path, tree):
		_screen.show_error("트리 저장 실패 — 콘솔 확인")
		return
	var cut_off := MetaTree.unreachable(tree)
	_screen.show_error("저장함: %s%s" % [tree_path, "" if cut_off.is_empty() else "  ·  루트와 끊긴 노드: %s" % ", ".join(cut_off)])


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
