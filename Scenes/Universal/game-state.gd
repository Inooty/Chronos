extends Node

var flags := {}

signal room_changed(room_id: String)
signal flag_changed(id: StringName)

var current_room := "home"

func set_room(room_id: String) -> void:
	current_room = room_id
	set_flag(&"visited_" + room_id)
	room_changed.emit(room_id)

func has_flag(id: StringName) -> bool:
	return flags.get(String(id), false)

func set_flag(id: StringName, value := true) -> void:
	flags[String(id)] = value
	flag_changed.emit(id)

func once(id: StringName) -> bool:
	if id == &"":
		return true
	if has_flag(id):
		return false
	set_flag(id)
	return true

func reset() -> void:
	flags.clear()
