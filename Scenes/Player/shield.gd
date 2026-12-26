extends CharacterBody2D


@onready var anim: AnimationPlayer = $ShieldPlayer
@export var rest_offset := Vector2(20, 0)
@export var stiffness := 432
@export var damping := 22.0
@export var max_speed := 600.0
@export var max_leash := 120.0

@export var collision_range := 48.0
@export var collision_return_range := 40.0

@onready var anchor: Node2D = $".."
@onready var ignored: CharacterBody2D = $"../.."

var _base_layer: int
var _base_mask: int
var _collision_on := true


func _ready() -> void:
	top_level = true
	add_collision_exception_with(ignored)
	_base_layer = collision_layer
	_base_mask = collision_mask
	global_position = anchor.to_global(rest_offset)

# Off = hidden and out of the physics, so it can't block or touch anything
func set_active(on: bool) -> void:
	visible = on
	set_deferred("process_mode", PROCESS_MODE_INHERIT if on else PROCESS_MODE_DISABLED)
	if on:
		velocity = Vector2.ZERO
		global_position = anchor.to_global(rest_offset)   # it stayed behind while it was off
		reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	var target := anchor.to_global(rest_offset)
	var accel := (target - global_position) * stiffness - velocity * damping
	velocity = (velocity + accel * delta).limit_length(max_speed)

	_update_collision()
	move_and_slide()

	if global_position.distance_to(target) > max_leash:
		global_position = target
		velocity = Vector2.ZERO

	global_rotation = anchor.global_rotation
	scale.y = signf(anchor.scale.y)

func _update_collision() -> void:
	var dist := global_position.distance_to(anchor.global_position)

	if _collision_on and dist > collision_range:
		_set_collision(false)
	elif not _collision_on and dist < collision_return_range:
		# Only turn it back on if it isn't inside a wall, otherwise it would get stuck
		if not test_move(global_transform, Vector2.ZERO):
			_set_collision(true)

func _set_collision(on: bool) -> void:
	_collision_on = on
	collision_layer = _base_layer if on else 0
	collision_mask = _base_mask if on else 0

func block(amount: int = 1, hitter_velocity: Vector2 = Vector2.ZERO, source_position: Vector2 = Vector2.INF) -> void:
	anim.play("shield")
	anim.seek(0.0, true)
