class_name MetaReport
extends RefCounted
## The 성도 page of the bench report (view only; edit in the game's debug edit mode): the node graph from
## data/meta_tree.json, each node's effect and cost, the total cost and what a full 성도 changes.

const FILE := "meta.html"
const CELL := Vector2(140, 84)
const BOX := Vector2(120, 46)
const PAD := 16.0
const LINK_BEND := 0.9  # sideways bulge of a bent link, in cell heights


static func html(data: Dictionary, tree: Dictionary, cfg: Dictionary) -> String:
	return DpsReport.page(data, FILE, "성도", "\n".join([
		"<h1>성도</h1>",
		"<p class=\"note\">루트는 처음부터 보유. 선행 노드(선으로 이어진 노드 중 루트에서 한 칸 더 가까운 노드)를 모두 보유해야 살 수 있다. 노드마다 가격이 정해져 있다. 수정은 게임 성도 화면의 [디버그] 편집 모드에서.</p>",
		graph_svg(tree),
		"<h2>노드</h2>", "<p>전부 사면 별가루 %d</p>" % MetaTree.total_cost(tree), _node_table(tree),
		"<h2>전부 보유했을 때 config</h2>", _config_table(tree, cfg),
	]), "", "")


## Boxes on the nodes' grid cells joined by their links; hovering a box shows its description.
static func graph_svg(tree: Dictionary) -> String:
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for entry in tree.nodes:
		low = low.min(_cell(entry))
		high = high.max(_cell(entry))
	var size := (high - low) * CELL + BOX + Vector2(PAD, PAD) * 2.0
	var at := func(entry): return (_cell(entry) - low) * CELL + BOX / 2.0 + Vector2(PAD, PAD)
	var parts: Array = []
	for entry in tree.nodes:
		for other in MetaTree.neighbors(tree, entry.id):
			if str(entry.id) < str(other):
				var a: Vector2 = at.call(entry)
				var b: Vector2 = at.call(MetaTree.node(tree, other))
				if MetaTreeEdit.is_hidden_link(tree, entry.id, other):  # bends around the node it would pass behind
					var control := (a + b) / 2.0 + (b - a).orthogonal().normalized() * CELL.y * LINK_BEND
					parts.append("<path class=\"meta-link\" fill=\"none\" d=\"M%.0f %.0f Q%.0f %.0f %.0f %.0f\"/>" % [a.x, a.y, control.x, control.y, b.x, b.y])
				else:
					parts.append("<line class=\"meta-link\" x1=\"%.0f\" y1=\"%.0f\" x2=\"%.0f\" y2=\"%.0f\"/>" % [a.x, a.y, b.x, b.y])
	for entry in tree.nodes:
		var center: Vector2 = at.call(entry)
		var corner := center - BOX / 2.0
		parts.append("<g class=\"meta-node%s\"><title>%s · %s%s</title><rect x=\"%.0f\" y=\"%.0f\" width=\"%.0f\" height=\"%.0f\" rx=\"4\"/><text class=\"name\" x=\"%.0f\" y=\"%.0f\" text-anchor=\"middle\">%s</text><text x=\"%.0f\" y=\"%.0f\" text-anchor=\"middle\">%s</text></g>" % [
			" root" if entry.id == tree.root else "", _escape(entry.name), _escape(entry.desc), _effect_title(entry),
			corner.x, corner.y, BOX.x, BOX.y, center.x, center.y - 3, _escape(entry.name), center.x, center.y + 14, _escape(_effect(entry))])
	return "<div class=\"wrap\"><svg class=\"meta\" width=\"%.0f\" height=\"%.0f\" viewBox=\"0 0 %.0f %.0f\">%s</svg></div>" % [size.x, size.y, size.x, size.y, "".join(parts)]


static func _node_table(tree: Dictionary) -> String:
	var rows: Array = tree.nodes.map(func(entry):
		var effect: Dictionary = entry.get("effect", {})
		return "<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>" % [
			_escape(entry.name), entry.id, _escape(entry.desc), entry.get("cost", "—"), _effect(entry), ", ".join(effect.get("paths", [])), ", ".join(MetaTree.neighbors(tree, entry.id))])
	return "<div class=\"wrap\"><table class=\"plain\"><thead><tr><th>노드</th><th>id</th><th>설명</th><th>가격</th><th>효과</th><th>config 경로</th><th>연결</th></tr></thead><tbody>%s</tbody></table></div>" % "".join(rows)


## Every config path a node touches: its base value and its value with every node owned.
static func _config_table(tree: Dictionary, cfg: Dictionary) -> String:
	var full := MetaTree.apply(cfg, tree, MetaState.initial().merged({"levels": MetaTree.all_owned(tree)}, true))
	var paths: Array = []
	for entry in tree.nodes:
		for path in entry.get("effect", {}).get("paths", []):
			if not paths.has(path):
				paths.append(path)
	var rows: Array = paths.map(func(path): return "<tr><td>%s</td><td>%s</td><td>%s</td></tr>" % [
		path, _value(MetaTree.get_path_value(cfg, path)), _value(MetaTree.get_path_value(full, path))])
	return "<div class=\"wrap\"><table class=\"plain\"><thead><tr><th>config 경로</th><th>기본</th><th>전부 보유</th></tr></thead><tbody>%s</tbody></table></div>" % "".join(rows)


static func _effect(entry: Dictionary) -> String:
	var effect: Dictionary = entry.get("effect", {})
	if effect.get("op", "") == "set":
		return "= %s" % _value(effect.value)
	return MetaTree.effect_text(entry)


static func _effect_title(entry: Dictionary) -> String:
	var effect: Dictionary = entry.get("effect", {})
	return "" if effect.is_empty() else " · %s %s" % [", ".join(effect.paths), _effect(entry)]


static func _value(value: Variant) -> String:
	return "—" if value == null else str(MetaTreeEdit.whole(value))


static func _cell(entry: Dictionary) -> Vector2:
	return Vector2(MetaTreeEdit.cell(entry))


static func _escape(text: Variant) -> String:
	return str(text).xml_escape()
