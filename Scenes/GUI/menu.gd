extends CanvasLayer

@onready var markers := {
	"home": $Control/Map/PlayerHome,
	"desert": $Control/Map/PlayerDesert,
	"shale": $Control/Map/PlayerShale,
	"temple": $Control/Map/PlayerTemple,
}

var isopen := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("inventory")
	hide()
	GameState.room_changed.connect(_update_markers)
	_update_markers(GameState.current_room)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("menu"):
		print("menu key, isopen = ", isopen)
		if isopen:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()

func open() -> void:
	_update_markers(GameState.current_room)
	show()
	isopen = true

func close() -> void:
	hide()
	isopen = false

func _update_markers(room_id: String) -> void:
	for id in markers:
		var marker: AnimatedSprite2D = markers[id]
		marker.visible = id == room_id
		if marker.visible:
			marker.play()
