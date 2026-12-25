extends "res://Scenes/Interactable/launch_jelly.gd"

# A launch jelly for the cylinder tower. It throws the player off the tower, sideways and up.
# Has to be a child of the Cylinder node.

@export var side_speed := 180.0   # + = right, - = left
@export var spin := 1.0           # how hard the tower spins the other way (0 = not at all)
@export var side_time := 0.5      # seconds before the player can steer again


func _on_body_entered(body: Node2D) -> void:
	if not body.is_in_group("player"):
		return
	super(body)   # the normal jelly: launch up, sound and animation
	body.velocity.x = side_speed
	body.recoil_timer = side_time   # player.gd leaves velocity.x alone while this runs
	if get_parent().has_method("throw_off"):
		get_parent().throw_off(side_speed * spin)
