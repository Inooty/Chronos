extends CanvasLayer

@onready var cursor: Sprite2D = $Cursor

func _ready() -> void:
	layer = 128
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	
func _process(delta: float) -> void:
	cursor.global_position = cursor.get_global_mouse_position()
