extends Area2D

const SAVE_MENU := preload("res://Scenes/GUI/Menus/savemenu.tscn")
const CURSOR_GROUP := "Cursor"   # must match the group name exactly, capitals too

@export var place_name := "Checkpoint"   # shown as the save name
@export var open_key: Key = KEY_E

var _player: Node2D = null
var _layer: CanvasLayer = null
var _touched := false   # already set as the respawn point during this visit


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


# Waits until the player stands on the ground, so they never respawn in mid-air
func _physics_process(_delta: float) -> void:
	if _player == null or _touched or _player.dead or RoomManager.transitioning:
		return
	if _player.is_on_floor():
		_touched = true
		SaveManager.set_checkpoint(get_tree().current_scene.scene_file_path, _player.global_position)


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		_player = body
		_touched = false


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
