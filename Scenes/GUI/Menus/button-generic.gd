extends Button

@export_file("*.tscn") var target_scene: String

func _pressed():
	RoomManager.change_room(target_scene)
