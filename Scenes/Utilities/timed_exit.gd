extends Timer
# Sends the game to another room when the timer runs out. Set the seconds with Wait Time.

@export_file("*.tscn") var target_room: String
@export var target_spawn: StringName = &""   # empty = where the player stands in that room
@export var fade_time := 0.66
@export var hold_time := 0.0   # seconds the old room takes to fade into Hold Color, with the sound off
@export var hold_color := Color("2b283b")
@export var lead_time := 0.0   # seconds the new room is heard before it is seen


func _ready() -> void:
	timeout.connect(_on_timeout)


func _on_timeout() -> void:
	if target_room == "":
		push_warning("TimedExit has no target_room set")
		return
	RoomManager.change_room(target_room, target_spawn, fade_time, null, hold_time, hold_color, lead_time)
