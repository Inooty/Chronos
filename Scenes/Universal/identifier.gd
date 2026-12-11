extends Node

enum Room { HOME, DESERT, SHALE, TEMPLE }

@export var room: Room = Room.HOME

func _ready() -> void:
	GameState.set_room(Room.keys()[room].to_lower())
