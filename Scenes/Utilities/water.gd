@tool
extends Sprite2D

func _ready() -> void:
	_zoom()

func _physics_process(delta: float) -> void:
	_zoom()

func _zoom():
	material.set_shader_parameter("y_zoom", get_viewport_transform().get_scale().y)
