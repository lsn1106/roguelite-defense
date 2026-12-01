extends RefCounted
## 성도 editing (debug edit mode): moving, linking, adding, removing and editing nodes, and saving the tree.

const SAVE_PATH := "user://test_meta_tree.json"

var t: SceneTree


func run(runner: SceneTree) -> void:
	t = runner
	_test_move_and_link()
	_test_add_and_remove()
	_test_fields()
	_test_save()


func _tree() -> Dictionary:
	return {"root": "root", "nodes": [
		{"id": "root", "name": "루트", "desc": "", "pos": [0, 0], "links": ["a"]},
		{"id": "a", "name": "A", "desc": "", "cost": 3, "pos": [1, 0], "links": [], "effect": {"op": "add", "paths": ["gold.start"], "value": 5}},
		{"id": "b", "name": "B", "desc": "", "cost": 3, "pos": [2, 0], "links": ["a"]},
	]}


func _test_move_and_link() -> void:
	var tree := _tree()
	var moved := MetaTreeEdit.move(tree, "a", Vector2i(1, 2))
	t.check(MetaTree.node(moved, "a").pos == [1, 2] and MetaTree.node(tree, "a").pos == [1, 0], "move places the node on a new cell and returns a new tree")
	t.check(MetaTreeEdit.move(tree, "a", Vector2i(2, 0)) == tree, "a node cannot move onto another node")
	t.check(MetaTreeEdit.node_at(tree, Vector2i(2, 0)) == "b" and MetaTreeEdit.node_at(tree, Vector2i(5, 5)) == "", "node_at finds the node on a cell")
	var linked := MetaTreeEdit.toggle_link(tree, "root", "b")
	t.check(MetaTree.neighbors(linked, "b").has("root"), "toggle_link links two unlinked nodes")
	var unlinked := MetaTreeEdit.toggle_link(tree, "b", "a")
	t.check(not MetaTree.neighbors(unlinked, "a").has("b") and MetaTree.neighbors(tree, "a").has("b"), "toggle_link removes a link, whichever side declared it")
	t.check(MetaTreeEdit.toggle_link(tree, "a", "a") == tree, "a node cannot link to itself")
	t.check(MetaTreeEdit.is_hidden_link(tree, "root", "b") and not MetaTreeEdit.is_hidden_link(tree, "root", "a"), "a straight link through another node's cell is hidden behind it")
	t.check(not MetaTreeEdit.is_hidden_link(MetaTreeEdit.move(tree, "a", Vector2i(1, 1)), "root", "b"), "and not once that node moves away")


func _test_add_and_remove() -> void:
	var tree := _tree()
	var added := MetaTreeEdit.add_node(tree, Vector2i(0, 1))
	var id: String = added.id
	t.check(id != "" and MetaTree.node(added.tree, id).pos == [0, 1] and tree.nodes.size() == 3, "add_node puts a new node with a fresh id on an empty cell")
	t.check(MetaTree.cost(added.tree, id) == MetaTreeEdit.NEW_COST, "a new node gets the default cost")
	t.check(MetaTreeEdit.add_node(tree, Vector2i(1, 0)).id == "", "add_node refuses an occupied cell")
	var second := MetaTreeEdit.add_node(added.tree, Vector2i(0, 2))
	t.check(second.id != id, "new ids don't repeat")
	var removed := MetaTreeEdit.remove_node(tree, "a")
	t.check(MetaTree.node(removed, "a").is_empty() and not MetaTree.neighbors(removed, "root").has("a") and not MetaTree.neighbors(removed, "b").has("a"), "remove_node drops the node and its links")
	t.check(MetaTreeEdit.remove_node(tree, "root") == tree, "the root cannot be removed")
	t.check(MetaTree.unreachable(tree).is_empty() and MetaTree.unreachable(removed) == ["b"], "unreachable lists nodes cut off from the root")


func _test_fields() -> void:
	var tree := _tree()
	var edited := MetaTreeEdit.set_fields(tree, "a", {"name": "새 이름", "desc": "설명", "cost": 7, "effect": {"op": "mult", "paths": ["orbit_cap"], "value": 2.0}})
	var a := MetaTree.node(edited, "a")
	t.check(a.name == "새 이름" and a.desc == "설명" and a.cost == 7 and a.effect.op == "mult", "set_fields replaces name, desc, cost and effect")
	t.check(MetaTree.node(tree, "a").name == "A", "set_fields returns a new tree")
	t.check(not MetaTree.node(MetaTreeEdit.set_fields(tree, "a", {"effect": {}}), "a").has("effect"), "an empty effect removes it")
	t.check(MetaTreeEdit.parse_value("false") == false and MetaTreeEdit.parse_value("1.5") == 1.5 and MetaTreeEdit.parse_value("x") == "x", "typed values: bools, numbers, else text")


func _test_save() -> void:
	var tree := _tree()
	var text := MetaTreeEdit.to_json(tree)
	t.check(text.count("\n    {\"id\"") == tree.nodes.size(), "the json keeps one node per line")
	t.check(MetaTreeEdit.save(SAVE_PATH, tree), "save writes the file")
	var loaded := MetaTree.load_tree(SAVE_PATH)
	t.check(loaded.nodes.size() == 3 and MetaTree.node(loaded, "a").effect.value == 5.0 and loaded.root == "root" and MetaTree.cost(loaded, "a") == 3, "a saved tree loads back")
	t.check(MetaTreeEdit.to_json(loaded) == text, "save and load round-trip to the same text")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
