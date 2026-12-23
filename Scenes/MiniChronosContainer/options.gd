extends Control

@onready var cursor: TextureRect = $TextureRect
@onready var buttons: Array = $VBoxContainer.get_children()

@export var offset := Vector2(0,0)

func _ready() -> void:
	for b in buttons:
		b.focus_entered.connect(_move_cursor.bind(b))
		b.mouse_entered.connect(b.grab_focus)
	buttons[0].grab_focus.call_deferred()

func _move_cursor(b: Button) -> void:
	var text_left := b.global_position.x + b.get_theme_stylebox("normal").get_margin(SIDE_LEFT)
	var x := text_left - cursor.size.x - 2
	var y := b.global_position.y + (b.size.y - cursor.size.y) / 2
	cursor.global_position = (Vector2(x, y) + offset).round()
