extends Area2D

@onready var player: AnimationPlayer = $AnimationPlayer
@onready var sound: AudioStreamPlayer2D = $Collection

@export var item: InvItem

var collected := false
var value: int = 1

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	if GameState.has_flag(_flag()):
		queue_free()   # picked up earlier in this save

func _on_body_entered(body: Node2D) -> void:
	if collected or not body.is_in_group("player"):
		return

	var grid = get_tree().get_first_node_in_group("inventory_grid")
	if grid == null or not grid.add_item(item):
		return  # no inventory found, or it's full

	collected = true
	GameState.set_flag(_flag())   # flags are part of the save
	set_deferred("monitoring", false)  # stop more pickups
	player.play("collect")
	sound.play()
	await sound.finished
	queue_free()

# One name per placed item, like "picked:res://Scenes/Rooms/water.tscn:Uranium"
func _flag() -> StringName:
	var room := get_tree().current_scene
	return StringName("picked:%s:%s" % [room.scene_file_path, room.get_path_to(self)])
