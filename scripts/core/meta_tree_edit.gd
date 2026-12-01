class_name MetaTreeEdit
extends RefCounted
## Editing the 성도 tree (debug edit mode): every edit returns a new tree; `save` writes it back as json with
## one node per line. Tree shape: see MetaTree.

const NEW_ID_PREFIX := "node_"
const NEW_NAME := "새 노드"
const NEW_COST := 1


static func cell(entry: Dictionary) -> Vector2i:
	return Vector2i(int(entry.pos[0]), int(entry.pos[1]))


## Id of the node on `at`, or "".
static func node_at(tree: Dictionary, at: Vector2i) -> String:
	for entry in tree.nodes:
		if cell(entry) == at:
			return entry.id
	return ""


## True when another node's cell lies on the straight line between two nodes (the line would hide behind it).
static func is_hidden_link(tree: Dictionary, a: String, b: String) -> bool:
	var from := cell(MetaTree.node(tree, a))
	var to := cell(MetaTree.node(tree, b))
	var step := to - from
	for entry in tree.nodes:
		var offset := cell(entry) - from
		if entry.id == a or entry.id == b or offset.x * step.y != offset.y * step.x:
			continue
		var along := offset.x * step.x + offset.y * step.y
		if along > 0 and along < step.x * step.x + step.y * step.y:
			return true
	return false


## Moves a node to an empty cell (unchanged when the cell is taken).
static func move(tree: Dictionary, node_id: String, to: Vector2i) -> Dictionary:
	if node_at(tree, to) != "":
		return tree
	return _with_node(tree, node_id, func(entry): return entry.merged({"pos": [to.x, to.y]}, true))


## Links two nodes, or unlinks them when linked (whichever side declared it).
static func toggle_link(tree: Dictionary, a: String, b: String) -> Dictionary:
	if a == b or MetaTree.node(tree, a).is_empty() or MetaTree.node(tree, b).is_empty():
		return tree
	if not MetaTree.neighbors(tree, a).has(b):
		return _with_node(tree, a, func(entry): return entry.merged({"links": entry.links + [b]}, true))
	return _map_nodes(tree, func(entry):
		if entry.id != a and entry.id != b:
			return entry
		var other := b if entry.id == a else a
		return entry.merged({"links": entry.links.filter(func(id): return id != other)}, true))


## {tree, id}: a new node on an empty cell; id "" (and the same tree) when the cell is taken.
static func add_node(tree: Dictionary, at: Vector2i) -> Dictionary:
	if node_at(tree, at) != "":
		return {"tree": tree, "id": ""}
	var number: int = tree.nodes.size()
	while not MetaTree.node(tree, NEW_ID_PREFIX + str(number)).is_empty():
		number += 1
	var id := NEW_ID_PREFIX + str(number)
	var entry := {"id": id, "name": NEW_NAME, "desc": "", "cost": NEW_COST, "pos": [at.x, at.y], "links": []}
	return {"tree": tree.merged({"nodes": tree.nodes + [entry]}, true), "id": id}


## Drops a node and every link to it; the root stays.
static func remove_node(tree: Dictionary, node_id: String) -> Dictionary:
	if node_id == tree.root:
		return tree
	var kept: Array = tree.nodes.filter(func(entry): return entry.id != node_id)
	return _map_nodes(tree.merged({"nodes": kept}, true), func(entry):
		return entry.merged({"links": entry.links.filter(func(id): return id != node_id)}, true))


## Replaces any of name, desc, cost and effect; an empty effect removes it.
static func set_fields(tree: Dictionary, node_id: String, fields: Dictionary) -> Dictionary:
	return _with_node(tree, node_id, func(entry):
		var result: Dictionary = entry.merged(fields, true)
		if result.get("effect", {}).is_empty():
			result.erase("effect")
		return result)


## Text typed into the editor as a json value: true/false, a number, else the text itself.
static func parse_value(text: String) -> Variant:
	var trimmed := text.strip_edges()
	if trimmed == "true" or trimmed == "false":
		return trimmed == "true"
	if trimmed.is_valid_float():
		return trimmed.to_float()
	return trimmed


static func to_json(tree: Dictionary) -> String:
	var lines: Array = tree.nodes.map(func(entry): return "    " + _inline(entry))
	return "{\n  \"root\": %s,\n  \"nodes\": [\n%s\n  ]\n}\n" % [JSON.stringify(tree.root), ",\n".join(lines)]


## One-line json with a space after commas and colons (the hand-written style of the file).
static func _inline(value: Variant) -> String:
	match typeof(value):
		TYPE_ARRAY:
			return "[%s]" % ", ".join(value.map(func(v): return _inline(v)))
		TYPE_DICTIONARY:
			return "{%s}" % ", ".join(value.keys().map(func(k): return "%s: %s" % [JSON.stringify(str(k)), _inline(value[k])]))
	return JSON.stringify(whole(value))


static func save(path: String, tree: Dictionary) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("MetaTreeEdit: cannot write %s (%s)" % [path, error_string(FileAccess.get_open_error())])
		return false
	file.store_string(to_json(tree))
	return true


## Whole floats as ints (recursively), so the json reads 5 rather than 5.0.
static func whole(value: Variant) -> Variant:
	match typeof(value):
		TYPE_FLOAT:
			return int(value) if value == floorf(value) else value
		TYPE_ARRAY:
			return value.map(func(v): return whole(v))
		TYPE_DICTIONARY:
			var result := {}
			for key in value:
				result[key] = whole(value[key])
			return result
	return value


static func _with_node(tree: Dictionary, node_id: String, change: Callable) -> Dictionary:
	return _map_nodes(tree, func(entry): return change.call(entry) if entry.id == node_id else entry)


static func _map_nodes(tree: Dictionary, change: Callable) -> Dictionary:
	return tree.merged({"nodes": tree.nodes.map(change)}, true)
