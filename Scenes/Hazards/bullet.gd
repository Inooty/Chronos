extends Area2D

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node2D) -> void:
	if body.has_method("block"):
		body.block(1, Vector2.ZERO)
		deactivate()
	elif body.has_method("take_damage"):
		body.take_damage(1, Vector2.ZERO)
		deactivate()

func deactivate() -> void:
	hide()
	set_deferred("monitoring", false)

func activate() -> void:
	show()
	set_deferred("monitoring", true)
