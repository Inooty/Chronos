class_name SaveData
extends Resource

@export var scene_path := ""
@export var position := Vector2.ZERO
@export var playtime := 0.0
@export var checkpoint_name := ""
@export var flags := {}
@export var rooms := {}
@export var inventory: Array[String] = []   # item file paths, "" = empty spot
