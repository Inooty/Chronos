extends Area2D

const SAVE_MENU := preload("res://Scenes/GUI/Menus/savemenu.tscn")
const CURSOR_GROUP := "Cursor"   # must match the group name exactly, capitals too

@export var place_name := "Checkpoint"   # shown as the save name
@export var open_key: Key = KEY_E

var _player: Node2D = null
var _layer: CanvasLayer = null


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		_player = body


func _on_body_exited(body: Node2D) -> void:
	if body == _player:
		_player = null


func _unhandled_input(event: InputEvent) -> void:
	if _player == null or _layer != null or RoomManager.transitioning:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == open_key:
		get_viewport().set_input_as_handled()
		_open_menu()


func _open_menu() -> void:
	get_tree().call_group(CURSOR_GROUP, "hide")

	var menu := SAVE_MENU.instantiate()
	menu.place_name = place_name
	menu.save_position = _player.global_position
	menu.closed.connect(_close_menu)

	# Keeps the menu on screen and above the game, wherever the camera is
	_layer = CanvasLayer.new()
	_layer.layer = 90
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS   # works while paused
	add_child(_layer)
	_layer.add_child(menu)

	# Same zoom as the game, with the box in the middle of the screen
	var box: Control = menu.get_node("Options")
	menu.scale = get_viewport().get_canvas_transform().get_scale()
	menu.position = get_viewport_rect().size / 2.0 - box.get_rect().get_center() * menu.scale

	get_tree().paused = true


func _close_menu() -> void:
	if _layer == null:
		return
	get_tree().call_group(CURSOR_GROUP, "show")
	get_tree().paused = false
	_layer.queue_free()
	_layer = null
