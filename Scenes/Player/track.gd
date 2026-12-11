extends Node2D

@export var follow_speed := 18.0
@export var min_distance := 8.0
@export var flip_deadzone := 6.0

func _process(delta: float) -> void:
	var to_mouse := get_global_mouse_position() - global_position

	if to_mouse.length() < min_distance:
		return

	if to_mouse.x < -flip_deadzone:
		scale.y = -1.0
	elif to_mouse.x > flip_deadzone:
		scale.y = 1.0

	var target_angle := to_mouse.angle()
	var weight := 1.0 - exp(-follow_speed * delta)
	global_rotation = lerp_angle(global_rotation, target_angle, weight)
