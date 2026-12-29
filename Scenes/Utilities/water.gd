@tool
extends Sprite2D

const MAX_RIPPLES := 16       # has to match MAX_RIPPLES in water.gdshader
const RIPPLE_LIFE := 2.5      # seconds
const RIPPLE_STEP := 14.0     # how far a body moves between two ripples, in pixels
const WALK_HEIGHT := 2.0      # wave height in pixels
const SPLASH_HEIGHT := 5.0
const SPLASH_SPEED := 300.0   # fall speed that makes the biggest splash
const SURFACE_DEPTH := 14.0   # bodies deeper than this don't disturb the surface
const APPROACH_HEIGHT := 24.0 # how far above the water fall speed is measured

var ripples: Array[Vector3] = []   # x position, age, height
var last_x := {}                   # body -> where it made its last ripple
var fall_speed := {}               # body near the water -> its recent fall speed
var approach_area: Area2D


func _ready() -> void:
	_zoom()
	if Engine.is_editor_hint():
		return
	material = material.duplicate()   # so two waters never share ripples

	var surface := _make_sensor(0.0, SURFACE_DEPTH)
	surface.body_entered.connect(_on_body_entered)
	surface.body_exited.connect(_on_body_exited)

	approach_area = _make_sensor(-APPROACH_HEIGHT, APPROACH_HEIGHT + SURFACE_DEPTH)
	approach_area.body_exited.connect(func(body: Node2D) -> void: fall_speed.erase(body))


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or ripples.is_empty():
		return

	for i in range(ripples.size() - 1, -1, -1):
		ripples[i].y += delta
		if ripples[i].y > RIPPLE_LIFE:
			ripples.remove_at(i)
	_send_ripples()


func _physics_process(delta: float) -> void:
	_zoom()
	if Engine.is_editor_hint():
		return

	# Landing sets velocity.y to 0 before the splash happens, so the speed fades out over a few frames
	for body in approach_area.get_overlapping_bodies():
		if body is CharacterBody2D:
			fall_speed[body] = maxf(body.velocity.y, fall_speed.get(body, 0.0) - 1500.0 * delta)

	for body: CharacterBody2D in last_x:
		if absf(body.global_position.x - last_x[body]) >= RIPPLE_STEP:
			last_x[body] = body.global_position.x
			_add_ripple(body.global_position.x, WALK_HEIGHT)


func _zoom() -> void:
	material.set_shader_parameter("y_zoom", get_viewport_transform().get_scale().y)


func _water_rect() -> Rect2:
	return get_global_transform() * get_rect()


# A strip as wide as the water, starting at top (0 is the surface, below 0 is above it).
# Built here so it always fits the sprite's size.
func _make_sensor(top: float, height: float) -> Area2D:
	var rect := _water_rect()
	var box := RectangleShape2D.new()
	box.size = Vector2(rect.size.x, height)
	var shape := CollisionShape2D.new()
	shape.shape = box

	var area := Area2D.new()
	area.top_level = true   # ignores the sprite's huge scale
	area.collision_layer = 0
	area.collision_mask = 0xFFFFFFFF
	area.monitorable = false
	area.add_child(shape)
	add_child(area)
	area.global_position = Vector2(rect.get_center().x, rect.position.y + top + height / 2.0)
	return area


func _on_body_entered(body: Node2D) -> void:
	# The shield is a CharacterBody2D inside the player, so it doesn't count as a second body
	if not body is CharacterBody2D or _has_body_parent(body):
		return
	last_x[body] = body.global_position.x
	var force := clampf(maxf(body.velocity.y, fall_speed.get(body, 0.0)) / SPLASH_SPEED, 0.0, 1.0)
	_add_ripple(body.global_position.x, lerpf(WALK_HEIGHT, SPLASH_HEIGHT, force))


func _on_body_exited(body: Node2D) -> void:
	last_x.erase(body)


func _has_body_parent(body: Node) -> bool:
	var parent := body.get_parent()
	while parent:
		if parent is CharacterBody2D:
			return true
		parent = parent.get_parent()
	return false


func _add_ripple(global_x: float, height: float) -> void:
	if ripples.size() >= MAX_RIPPLES:
		ripples.pop_front()
	ripples.append(Vector3(global_x - _water_rect().position.x, 0.0, height))
	_send_ripples()


func _send_ripples() -> void:
	var data := PackedVector3Array(ripples)
	data.resize(MAX_RIPPLES)   # unused slots are zero, and the shader skips height 0
	material.set_shader_parameter("ripples", data)
