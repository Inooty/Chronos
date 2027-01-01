extends Node

# Everyone the player must talk to before the house opens again.
# Each name must match the Speaker of that NPC's Dialogue Area exactly, capitals too.
const TOWN_NPCS: Array[String] = [
	"Claude",
	"Party Dino",
	"Fisherman",
	"Walter",
	"Mini Dino",
	"Eggswart",
	"Business Man (Alien)",
	"Jerry",
	"Lebron Dames",
]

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

# Flags are part of the save, so who you talked to is saved too
func mark_talked(npc: String) -> void:
	var id := StringName("talked_" + npc)
	if npc in TOWN_NPCS and not has_flag(id):
		set_flag(id)

func npcs_left() -> int:
	var left := 0
	for npc in TOWN_NPCS:
		if not has_flag(StringName("talked_" + npc)):
			left += 1
	return left

func reset() -> void:
	flags.clear()
