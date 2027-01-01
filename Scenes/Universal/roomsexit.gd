extends Area2D

@export_file("*.tscn") var target_room: String
@export var target_spawn: StringName = &""
@export var fade_time := 0.3

var player_inside := false


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _process(_delta: float) -> void:
	if player_inside and Input.is_action_just_pressed("interact") and not _dialogue_open():
		# An NPC may start talking on this same press, so wait a frame and look again
		await get_tree().process_frame
		if _dialogue_open():
			return

		if target_room == "":
			push_warning("RoomExit has no target_room set")
			return

		if not _can_leave():
			return

		RoomManager.change_room(target_room, target_spawn, fade_time)


# Scripts that extend this one can return false here to keep the exit shut (see town-door.gd)
func _can_leave() -> bool:
	return true


# Every dialogue box is in the "dialogue" group for as long as it exists
func _dialogue_open() -> bool:
	return get_tree().get_first_node_in_group("dialogue") != null


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		player_inside = true


func _on_body_exited(body: Node2D) -> void:
	if body.is_in_group("player"):
		player_inside = false
