extends Node2D
# Holds the cutscene on its first frame for a moment, then starts everything together.

@export var start_delay := 2.0   # seconds

@onready var anim: AnimationPlayer = $AnimationPlayer
@onready var door: AnimatedSprite2D = $CylinderTest/MoonshiredoorOpen
@onready var exit_timer: Timer = $TimedExit


func _ready() -> void:
	anim.play("idle")
	anim.seek(0.0, true)   # show the first frame now, or the room is visible during the wait
	anim.pause()
	door.pause()
	exit_timer.stop()

	await get_tree().create_timer(start_delay, false).timeout   # false = stops while the game is paused

	anim.play("idle")
	door.play()
	exit_timer.start()
