extends Area2D

@onready var player: AnimationPlayer = $AnimationPlayer
@onready var sound: AudioStreamPlayer2D = $Collection

@export var item: InvItem

var collected := false
var value: int = 1

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node2D) -> void:
	if collected or not body.is_in_group("player"):
		return

	var grid = get_tree().get_first_node_in_group("inventory_grid")
	if grid == null or not grid.add_item(item):
		return  # no inventory found, or it's full

	collected = true
	set_deferred("monitoring", false)  # stop more pickups
	player.play("collect")
	sound.play()
	await sound.finished
	queue_free()
