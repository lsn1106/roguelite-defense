class_name MetaTree
extends RefCounted
## The 성도 (meta tree): a graph of nodes from data/meta_tree.json, purchases and refunds, and the
## config overlay that turns owned nodes into run parameters.
## Tree: {root: node_id, nodes: [Node]}
## Node: {id, name, desc, cost (shards; not on the root), pos: [x, y], links: [node_id] (both ways),
##        effect?: {op: "mult"|"add"|"set"|"max", paths: ["dotted.config.path"], value, min?},
##        clear_stage?: stage number (1-based) that must be cleared before the node can be bought}
## The root is owned from the start. A node's prerequisites are its neighbours one link closer to the root;
## it can be bought, for its own fixed cost, once all of them are owned (AND). Neighbours of owned nodes show
## even while locked.

const REQUIRED_NODE_KEYS := ["id", "name", "desc", "pos", "links"]


## Returns {} (and reports why) when the file is missing or malformed.
static func load_tree(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY or typeof(parsed.get("nodes")) != TYPE_ARRAY or not parsed.has("root"):
		push_error("MetaTree: %s is missing, or lacks root or a nodes array" % path)
		return {}
	for node in parsed.nodes:
		var missing := REQUIRED_NODE_KEYS.filter(func(key): return not node.has(key))
		if node.get("id") != parsed.root and not node.has("cost"):
			missing.append("cost")
		if not missing.is_empty():
			push_error("MetaTree: node %s missing %s" % [node.get("id", "?"), missing])
			return {}
	if node(parsed, parsed.root).is_empty():
		push_error("MetaTree: root %s is not a node" % parsed.root)
		return {}
	return parsed


static func node(tree: Dictionary, node_id: String) -> Dictionary:
	for entry in tree.get("nodes", []):
		if entry.id == node_id:
			return entry
	return {}


## Linked nodes, whichever side declared the link.
static func neighbors(tree: Dictionary, node_id: String) -> Array:
	var result: Array = []
	for entry in tree.get("nodes", []):
		if entry.id == node_id:
			for linked in entry.links:
				if not result.has(linked):
					result.append(linked)
		elif entry.links.has(node_id) and not result.has(entry.id):
			result.append(entry.id)
	return result


static func is_owned(meta: Dictionary, tree: Dictionary, node_id: String) -> bool:
	return node_id == tree.get("root") or MetaState.level(meta, node_id) > 0


## Shards a node costs (0 for the root and unknown ids).
static func cost(tree: Dictionary, node_id: String) -> int:
	return int(node(tree, node_id).get("cost", 0))


## Shards every node costs together.
static func total_cost(tree: Dictionary) -> int:
	return tree.nodes.reduce(func(sum, entry): return sum + int(entry.get("cost", 0)), 0)


## Links from the root to each node it reaches: {node_id: links}.
static func depths(tree: Dictionary) -> Dictionary:
	var depth := {tree.root: 0}
	var frontier: Array = [tree.root]
	while not frontier.is_empty():
		var next: Array = []
		for id in frontier:
			for linked in neighbors(tree, id):
				if not depth.has(linked):
					depth[linked] = int(depth[id]) + 1
					next.append(linked)
		frontier = next
	return depth


## Neighbours one link closer to the root, in link order: all must be owned before the node can be bought.
static func prerequisites(tree: Dictionary, node_id: String) -> Array:
	var depth := depths(tree)
	if not depth.has(node_id):
		return []
	return neighbors(tree, node_id).filter(func(id): return int(depth.get(id, -1)) == int(depth[node_id]) - 1)


## Not owned yet, reached from the root, with every prerequisite owned and its `clear_stage` cleared.
static func is_available(meta: Dictionary, tree: Dictionary, node_id: String) -> bool:
	if node(tree, node_id).is_empty() or is_owned(meta, tree, node_id) or not is_stage_met(meta, tree, node_id):
		return false
	var needed := prerequisites(tree, node_id)
	return not needed.is_empty() and needed.all(func(id): return is_owned(meta, tree, id))


## True when the node names no `clear_stage` or that stage has been cleared.
static func is_stage_met(meta: Dictionary, tree: Dictionary, node_id: String) -> bool:
	var stage := int(node(tree, node_id).get("clear_stage", 0))
	return stage <= 0 or MetaState.clears(meta, stage - 1) > 0


## Owned nodes and their neighbours (locked ones too); the rest stay hidden.
static func is_visible(meta: Dictionary, tree: Dictionary, node_id: String) -> bool:
	if node(tree, node_id).is_empty():
		return false
	return is_owned(meta, tree, node_id) or neighbors(tree, node_id).any(func(id): return is_owned(meta, tree, id))


static func can_buy(meta: Dictionary, tree: Dictionary, node_id: String) -> bool:
	return is_available(meta, tree, node_id) and int(meta.shards) >= cost(tree, node_id)


static func buy(meta: Dictionary, tree: Dictionary, node_id: String) -> Dictionary:
	assert(can_buy(meta, tree, node_id), "cannot buy %s" % node_id)
	return meta.merged({
		"shards": int(meta.shards) - cost(tree, node_id),
		"levels": meta.levels.merged({node_id: 1}, true),
	}, true)


## Owned, not the root, and no other owned node needs it as a prerequisite.
static func can_refund(meta: Dictionary, tree: Dictionary, node_id: String) -> bool:
	if node_id == tree.get("root") or MetaState.level(meta, node_id) <= 0:
		return false
	return _owned_ids(meta, tree).all(func(id): return id == node_id or not prerequisites(tree, id).has(node_id))


## Gives back the node's cost.
static func refund(meta: Dictionary, tree: Dictionary, node_id: String) -> Dictionary:
	assert(can_refund(meta, tree, node_id), "cannot refund %s" % node_id)
	return _without(meta, node_id).merged({"shards": int(meta.shards) + cost(tree, node_id)}, true)


## Buys open nodes in tree order, again and again, until nothing is affordable.
static func buy_in_order(meta: Dictionary, tree: Dictionary) -> Dictionary:
	var current := meta
	var bought := true
	while bought:
		bought = false
		for entry in tree.nodes:
			if can_buy(current, tree, entry.id):
				current = buy(current, tree, entry.id)
				bought = true
				break
	return current


## Levels owning every node (benches and tests of a full 성도).
static func all_owned(tree: Dictionary) -> Dictionary:
	var levels := {}
	for entry in tree.nodes:
		if entry.id != tree.root:
			levels[entry.id] = 1
	return levels


## Nodes no path of links joins to the root (they could never be bought), in tree order.
static func unreachable(tree: Dictionary) -> Array:
	var reached := depths(tree)
	return tree.nodes.filter(func(entry): return not reached.has(entry.id)).map(func(entry): return entry.id)


## A copy of `cfg` with every owned node's effect applied.
static func apply(cfg: Dictionary, tree: Dictionary, meta: Dictionary) -> Dictionary:
	var result := cfg.duplicate(true)
	for entry in tree.get("nodes", []):
		if not entry.has("effect") or not is_owned(meta, tree, entry.id):
			continue
		for path in entry.effect.paths:
			var current = get_path_value(result, path)
			if current == null:
				push_error("MetaTree: %s targets missing config path %s" % [entry.id, path])
				continue
			_set_path_value(result, path, _effect_value(entry.effect, current))
	return result


static func get_path_value(cfg: Dictionary, path: String) -> Variant:
	var value: Variant = cfg
	for key in path.split("."):
		if typeof(value) != TYPE_DICTIONARY or not value.has(key):
			return null
		value = value[key]
	return value


## What the node does, from its effect ("" for on/off nodes and the root).
static func effect_text(entry: Dictionary) -> String:
	var effect: Dictionary = entry.get("effect", {})
	match effect.get("op", ""):
		"add":
			return "%s%s" % ["+" if float(effect.value) >= 0.0 else "", _number(effect.value)]
		"mult":
			return "×%s" % _number(effect.value)
		"max":
			return _number(effect.value)
	return ""


static func _number(value: Variant) -> String:
	var number := float(value)
	return str(int(number)) if number == floorf(number) else str(number)


static func _effect_value(effect: Dictionary, current: Variant) -> Variant:
	match effect.op:
		"mult":
			return float(current) * float(effect.value)
		"add":
			return maxf(float(current) + float(effect.value), float(effect.get("min", -INF)))
		"set":
			return effect.value
		"max":  # order-free steps: the largest owned value wins
			return maxf(float(current), float(effect.value))
	push_error("MetaTree: unknown op %s" % effect.op)
	return current


static func _owned_ids(meta: Dictionary, tree: Dictionary) -> Array:
	return meta.levels.keys().filter(func(id): return int(meta.levels[id]) > 0 and id != tree.get("root") and not node(tree, id).is_empty())


static func _without(meta: Dictionary, node_id: String) -> Dictionary:
	var levels: Dictionary = meta.levels.duplicate()
	levels.erase(node_id)
	return meta.merged({"levels": levels}, true)


## Writes into `target`, which must be a private copy (see apply).
static func _set_path_value(target: Dictionary, path: String, value: Variant) -> void:
	var keys := path.split(".")
	var parent: Dictionary = target
	for i in keys.size() - 1:
		parent = parent[keys[i]]
	parent[keys[keys.size() - 1]] = value
