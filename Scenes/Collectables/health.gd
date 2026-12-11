extends Area2D

@onready var sound: AudioStreamPlayer2D = $Collection
@onready var anim: AnimationPlayer = $AnimationPlayer

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node2D) -> void:
	$CollisionShape2D.set_deferred("disabled", true)
	if body.has_method("heal"):
		body.heal(1)
		sound.play()
		anim.play("collect")
		await anim.animation_finished

		queue_free()
