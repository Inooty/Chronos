extends "res://Scenes/Universal/roomsexit.gd"
# A room exit that stays locked until the player has talked to everyone in GameState.TOWN_NPCS.
# While it is locked, a dialogue box says how many people are left.

const DIALOGUE_SCENE := preload("res://Scenes/Dialogue/dialogue.tscn")

@export_multiline var locked_text := "It's locked.[pause=0.4] You still have to talk to %s in town."
@export var textspeed := 25.0
@export var textsound: AudioStream = preload("res://Assets/SFX/shoot.wav")


# roomsexit.gd asks this before it changes the room
func _can_leave() -> bool:
	var left := GameState.npcs_left()
	if left == 0:
		return true
	_show_locked(left)
	return false


func _show_locked(left: int) -> void:
	var line := DialogueText.new()
	line.text = locked_text.replace("%s", "1 more person" if left == 1 else "%d more people" % left)
	line.textspeed = textspeed
	line.textsound = textsound

	var lines: Array[DE] = [line]
	var box := DIALOGUE_SCENE.instantiate()
	box.dialogue = lines
	box.origin = self
	box.layer = 100
	box.lock_player = true   # the box unlocks the player again when it closes
	for p in get_tree().get_nodes_in_group("player"):
		if "move" in p:
			p.move = false
	get_tree().current_scene.add_child(box)
