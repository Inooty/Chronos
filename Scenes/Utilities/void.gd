@tool
extends Node2D

# Editor: a fixed preview window centered on this node's origin.
# Game: the effect follows the active camera and covers the screen.

const PREVIEW_SIZE := Vector2i(1152, 648)

@onready var sub: SubViewport = $SubViewport
@onready var rect: TextureRect = $TextureRect


func _ready() -> void:
	process_priority = 100  # run after the camera has moved
	rect.texture = sub.get_texture()
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		var half := Vector2(PREVIEW_SIZE) / 2.0
		sub.size = PREVIEW_SIZE
		sub.canvas_transform = Transform2D(0.0, half)
		rect.size = Vector2(PREVIEW_SIZE)
		rect.scale = Vector2.ONE
		rect.position = -half
		return

	var vp := get_viewport()
	var screen := vp.get_visible_rect().size
	sub.size = Vector2i(screen)

	var cam := vp.get_canvas_transform() # world -> screen
	sub.canvas_transform = cam * global_transform

	rect.size = screen
	rect.scale = Vector2.ONE / cam.get_scale()
	rect.global_position = cam.affine_inverse() * Vector2.ZERO
