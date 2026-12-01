extends HBoxContainer
## 성도 edit mode: fields of the selected node (name, desc, cost, effect op / config paths / value) and an apply
## button. Paths are comma separated; the value is typed (true/false, number, else text).

signal applied(fields: Dictionary)

const OPS := ["", "add", "mult", "set", "max"]
const OP_NAMES := ["효과 없음", "add", "mult", "set", "max"]

var _name := _field("이름", 110)
var _desc := _field("설명", 150)
var _cost := _field("가격", 50)
var _op := OptionButton.new()
var _paths := _field("config 경로 (쉼표로 구분)", 200)
var _value := _field("값", 70)
var _entry := {}


func _init() -> void:
	add_theme_constant_override("separation", 6)
	for op_name in OP_NAMES:
		_op.add_item(op_name)
	_op.focus_mode = FOCUS_NONE
	var apply := Button.new()
	apply.text = "적용"
	apply.focus_mode = FOCUS_NONE
	apply.pressed.connect(func(): applied.emit(fields()))
	for control in [_name, _desc, _cost, _op, _paths, _value, apply]:
		add_child(control)
	show_node({})


## Fills the fields from a node ({} clears and disables them).
func show_node(entry: Dictionary) -> void:
	_entry = entry
	var effect: Dictionary = entry.get("effect", {})
	_name.text = str(entry.get("name", ""))
	_desc.text = str(entry.get("desc", ""))
	_cost.text = str(entry.get("cost", ""))
	_op.select(maxi(0, OPS.find(effect.get("op", ""))))
	_paths.text = ", ".join(effect.get("paths", []))
	_value.text = "" if not effect.has("value") else str(MetaTreeEdit.whole(effect.value))
	for control in [_name, _desc, _paths, _value]:
		control.editable = not entry.is_empty()
	_cost.editable = entry.has("cost")  # the root has no cost
	_op.disabled = entry.is_empty()


## The fields as set_fields input; extra effect keys (min) carry over while the op stays.
func fields() -> Dictionary:
	var op: String = OPS[_op.selected]
	var effect := {}
	if op != "":
		var paths: Array = Array(_paths.text.split(",", false)).map(func(p): return p.strip_edges())
		var kept: Dictionary = _entry.get("effect", {}) if _entry.get("effect", {}).get("op", "") == op else {}
		effect = kept.merged({"op": op, "paths": paths, "value": MetaTreeEdit.parse_value(_value.text)}, true)
	var result := {"name": _name.text, "desc": _desc.text, "effect": effect}
	if _entry.has("cost"):
		result["cost"] = maxi(0, _cost.text.to_int())
	return result


static func _field(hint: String, width: float) -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = hint
	edit.custom_minimum_size = Vector2(width, 0)
	return edit
