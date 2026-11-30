class_name MetaTree
extends RefCounted
## The 성도 (meta tree): node definitions from data/meta_tree.json, costs, purchases, and the
## config overlay that turns node levels into run parameters.
## Node: {id, name, branch, desc, max_level, base_cost, cost_growth,
##        effect: {op: "mult"|"add"|"set"|"table", paths: ["dotted.config.path"], value, min?, values? (table: one value per level)},
##        requires?: node_id that must be owned first}

const REQUIRED_NODE_KEYS := ["id", "name", "branch", "desc", "max_level", "base_cost", "cost_growth", "effect"]


## Returns {} (and reports why) when the file is missing or malformed.
static func load_tree(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY or typeof(parsed.get("nodes")) != TYPE_ARRAY:
		push_error("MetaTree: %s is missing or has no nodes array" % path)
		return {}
	for node in parsed.nodes:
		var missing := REQUIRED_NODE_KEYS.filter(func(key): return not node.has(key))
		if not missing.is_empty():
			push_error("MetaTree: node %s missing %s" % [node.get("id", "?"), missing])
			return {}
	return parsed


static func node(tree: Dictionary, node_id: String) -> Dictionary:
	for entry in tree.get("nodes", []):
		if entry.id == node_id:
			return entry
	return {}


static func cost(entry: Dictionary, level: int) -> int:
	return roundi(float(entry.base_cost) * pow(float(entry.cost_growth), level))


static func is_maxed(meta: Dictionary, entry: Dictionary) -> bool:
	return MetaState.level(meta, entry.id) >= int(entry.max_level)


## True when the node's requirement (if any) is owned.
static func is_available(meta: Dictionary, tree: Dictionary, entry: Dictionary) -> bool:
	return not entry.has("requires") or MetaState.level(meta, entry.requires) > 0


static func can_buy(meta: Dictionary, tree: Dictionary, node_id: String) -> bool:
	var entry := node(tree, node_id)
	if entry.is_empty() or is_maxed(meta, entry) or not is_available(meta, tree, entry):
		return false
	return int(meta.shards) >= cost(entry, MetaState.level(meta, node_id))


static func buy(meta: Dictionary, tree: Dictionary, node_id: String) -> Dictionary:
	assert(can_buy(meta, tree, node_id), "cannot buy %s" % node_id)
	var level := MetaState.level(meta, node_id)
	return meta.merged({
		"shards": int(meta.shards) - cost(node(tree, node_id), level),
		"levels": meta.levels.merged({node_id: level + 1}, true),
	}, true)


## Buys the cheapest affordable node, again and again, until nothing is affordable (ties: tree order).
static func buy_cheapest(meta: Dictionary, tree: Dictionary) -> Dictionary:
	var current := meta
	while true:
		var best := ""
		var best_cost := 0
		for entry in tree.nodes:
			if can_buy(current, tree, entry.id):
				var price := cost(entry, MetaState.level(current, entry.id))
				if best == "" or price < best_cost:
					best = entry.id
					best_cost = price
		if best == "":
			return current
		current = buy(current, tree, best)
	return current


## A copy of `cfg` with every purchased node's effect applied `level` times.
static func apply(cfg: Dictionary, tree: Dictionary, meta: Dictionary) -> Dictionary:
	var result := cfg.duplicate(true)
	for entry in tree.get("nodes", []):
		var level := MetaState.level(meta, entry.id)
		if level <= 0:
			continue
		for path in entry.effect.paths:
			var current = get_path_value(result, path)
			if current == null:
				push_error("MetaTree: %s targets missing config path %s" % [entry.id, path])
				continue
			_set_path_value(result, path, _effect_value(entry.effect, current, level))
	return result


static func get_path_value(cfg: Dictionary, path: String) -> Variant:
	var value: Variant = cfg
	for key in path.split("."):
		if typeof(value) != TYPE_DICTIONARY or not value.has(key):
			return null
		value = value[key]
	return value


## What buying the next level does, from the node's effect ("" when maxed or for on/off nodes).
static func next_effect(entry: Dictionary, level: int) -> String:
	if level >= int(entry.max_level):
		return ""
	var effect: Dictionary = entry.effect
	match effect.op:
		"add":
			return "다음 +%s" % _number(effect.value)
		"mult":
			return "다음 ×%s" % _number(effect.value)
		"table":
			return "다음 %s" % _number(effect.values[mini(level, effect.values.size() - 1)])
	return ""


static func _number(value: Variant) -> String:
	var number := float(value)
	return str(int(number)) if number == floorf(number) else str(number)


static func _effect_value(effect: Dictionary, current: Variant, level: int) -> Variant:
	match effect.op:
		"mult":
			return float(current) * pow(float(effect.value), level)
		"add":
			return maxf(float(current) + float(effect.value) * level, float(effect.get("min", -INF)))
		"set":
			return effect.value
		"table":  # explicit value per level (values[level - 1]); the last entry holds past the end
			var values: Array = effect.values
			return values[mini(level, values.size()) - 1]
	push_error("MetaTree: unknown op %s" % effect.op)
	return current


## Writes into `target`, which must be a private copy (see apply).
static func _set_path_value(target: Dictionary, path: String, value: Variant) -> void:
	var keys := path.split(".")
	var parent: Dictionary = target
	for i in keys.size() - 1:
		parent = parent[keys[i]]
	parent[keys[keys.size() - 1]] = value
