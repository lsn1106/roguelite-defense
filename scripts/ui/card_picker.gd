extends Control
## Modal card choice with the upcoming segment's enemy preview,
## followed by a muzzle choice when an ability card has several valid targets.

signal card_chosen(index: int)
signal muzzle_chosen(index: int)

const CARD_SIZE := Vector2(260, 190)
const CARD_BG := Color(0.13, 0.14, 0.17)
const CARD_PADDING := 14.0

var _title: Label
var _preview: Label
var _cards: HBoxContainer


func _init() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.set_anchors_preset(PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(PRESET_FULL_RECT)
	add_child(center)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	center.add_child(column)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 26)
	column.add_child(_title)
	_preview = Label.new()
	_preview.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
	column.add_child(_preview)
	_cards = HBoxContainer.new()
	_cards.add_theme_constant_override("separation", 16)
	column.add_child(_cards)


func show_offer(cards: Array, title: String, preview_text: String) -> void:
	_title.text = title
	_preview.text = preview_text
	for child in _cards.get_children():
		child.queue_free()
	for i in cards.size():
		_cards.add_child(_make_card(i, cards[i], card_chosen))
	show()


## `options`: one entry per muzzle {title, body, color, enabled}.
func show_muzzle_choice(options: Array, ability_name: String) -> void:
	_title.text = "%s — 붙일 총구 선택" % ability_name
	_preview.text = "능력 슬롯이 남아 있고, 같은 능력이 없는 총구만 고를 수 있다"
	for child in _cards.get_children():
		child.queue_free()
	for i in options.size():
		_cards.add_child(_make_card(i, options[i], muzzle_chosen))
	show()


func _make_card(index: int, card: Dictionary, chosen: Signal) -> Button:
	var button := Button.new()
	button.custom_minimum_size = CARD_SIZE
	button.focus_mode = FOCUS_NONE
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text = "[%d] %s\n%s" % [index + 1, card.title, card.body]
	button.add_theme_color_override("font_color", card.color)
	button.add_theme_color_override("font_hover_color", card.color.lightened(0.3))
	button.add_theme_stylebox_override("normal", _card_style(card.color, 1))
	button.add_theme_stylebox_override("hover", _card_style(card.color, 3))
	button.add_theme_stylebox_override("pressed", _card_style(card.color, 3))
	button.add_theme_stylebox_override("disabled", _card_style(Color(0.3, 0.3, 0.3), 1))
	button.disabled = not card.get("enabled", true)
	button.pressed.connect(chosen.emit.bind(index))
	return button


func _card_style(border: Color, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = CARD_BG
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(CARD_PADDING)
	return style
