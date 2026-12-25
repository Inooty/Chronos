@tool
extends Node2D

# Everything you put under this node (particles, sprites) turns into void.
#
# All void nodes in a room share ONE SubViewport. The shapes only draw on their own visibility
# layer, which the screen skips and the SubViewport shows. The first visible void node in the
# tree owns the SubViewport and draws the result, so its place in the tree sets the draw order.

const VOID_LAYER := 20
const VOID_BIT := 1 << (VOID_LAYER - 1)
const GROUP := &"void_fx"
const MERGE_SHADER := preload("res://Assets/Shaders/void.gdshader")
const SHAPE_SHADER := preload("res://Assets/Shaders/void_shape.gdshader")

@export var outline_color := Color(1, 0.98, 0.88):
	set(value):
		outline_color = value
		if _shape_material:
			_shape_material.set_shader_parameter("outline_color", value)

var _shape_material: ShaderMaterial
var _sub: SubViewport = null     # only the owner has these two
var _screen: Sprite2D = null


func _ready() -> void:
	process_priority = 100   # run after the camera has moved
	add_to_group(GROUP)
	_shape_material = ShaderMaterial.new()
	_shape_material.shader = SHAPE_SHADER
	_shape_material.set_shader_parameter("outline_color", outline_color)

	get_viewport().set_canvas_cull_mask_bit(VOID_LAYER - 1, false)
	_put_on_void_layer(self)

	# A shape is only drawn if its parents are on the layer too.
	# Set through RenderingServer so the editor doesn't save it into your scenes.
	var p: Node = self
	while p is CanvasItem:
		RenderingServer.canvas_item_set_visibility_layer(p.get_canvas_item(), p.visibility_layer | VOID_BIT)
		p = p.get_parent()


func _put_on_void_layer(node: Node) -> void:
	for c in node.get_children():
		if c is CanvasItem:
			RenderingServer.canvas_item_set_visibility_layer(c.get_canvas_item(), VOID_BIT)
			RenderingServer.canvas_item_set_material(c.get_canvas_item(), _shape_material.get_rid())
			_put_on_void_layer(c)


func _process(_delta: float) -> void:
	if _find_owner() != self:
		_remove_screen()
		return
	if _sub == null:
		_add_screen()

	var vp := get_viewport()
	var size := vp.get_visible_rect().size
	var cam := vp.get_canvas_transform()   # world -> screen
	if Engine.is_editor_hint():
		cam = vp.global_canvas_transform * cam   # the editor keeps its zoom and scroll here

	_sub.size = Vector2i(size)
	_sub.canvas_transform = cam
	_screen.global_transform = cam.affine_inverse()   # cover the screen, wherever this node is


func _find_owner() -> Node:
	for n in get_tree().get_nodes_in_group(GROUP):   # in tree order
		if n.is_visible_in_tree() and not n.is_queued_for_deletion():
			return n
	return null


func _add_screen() -> void:
	_sub = SubViewport.new()
	_sub.transparent_bg = true
	_sub.disable_3d = true
	_sub.world_2d = get_world_2d()   # look at the same world as the screen...
	_sub.canvas_cull_mask = VOID_BIT   # ...but only at the void layer
	_sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_sub, false, INTERNAL_MODE_BACK)

	var merge := ShaderMaterial.new()
	merge.shader = MERGE_SHADER
	merge.set_shader_parameter("outline_thickness", 3.0)
	merge.set_shader_parameter("outline_from_shapes", true)

	_screen = Sprite2D.new()
	_screen.centered = false
	_screen.texture = _sub.get_texture()
	_screen.material = merge
	_screen.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_screen, false, INTERNAL_MODE_BACK)


func _remove_screen() -> void:
	if _sub == null:
		return
	_screen.queue_free()
	_sub.queue_free()
	_screen = null
	_sub = null
