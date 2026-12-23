extends Button

func _pressed() -> void:
	get_tree().call_group("Cursor", "show")
	get_tree().paused = false
	queue_free()
