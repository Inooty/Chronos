extends Area2D

@export var damage: int = 1

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node2D) -> void:
	if body.has_method("take_damage"):
		body.take_damage(damage, Vector2.ZERO)

# The player's sword (hit.gd) calls this. A hazard needs this function to count as hit,
# and that hit is what pushes the player back. Health, a flash or a sound can go here.
func take_damage(_amount: int, _hitter_velocity := Vector2.ZERO, _source_position := Vector2.INF) -> void:
	pass
