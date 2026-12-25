extends Area2D

signal hit_landed(target: Node)

@export var damage := 1
var already_hit: Array[Node] = []

func _ready() -> void:
	monitoring = false
	body_entered.connect(_hit)
	area_entered.connect(_hit)

func _hit(target: Node) -> void:
	if target == owner or target in already_hit:   # owner is the player holding the sword
		return
	if target.has_method("take_damage"):
		already_hit.append(target)
		target.take_damage(damage, Vector2.ZERO, global_position)
		hit_landed.emit(target)

func start_swing() -> void:
	already_hit.clear()
	monitoring = true

func end_swing() -> void:
	monitoring = false
