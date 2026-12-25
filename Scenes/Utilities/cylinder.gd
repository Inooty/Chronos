@tool
extends Node2D

# A round tower made of normal tiles.
#
# Paint TileMapLayer children flat, inside the box drawn in the editor. In the game the flat
# picture goes into a SubViewport and the cylinder shader wraps it around the tower.
# The painted layers turn invisible but stay solid, so the player really stands on them.
#
# The player stays at the middle of the tower while the tiles slide past underneath.
# That way the tile the shader shows at the middle is the same tile the player touches.
#
# Other things can be children of this node too. Place them on the flat tiles in the editor:
# - RigidBody2D: falls, lands on the tiles and turns with the tower.
# - Anything else (hazards, pickups, sprites): stuck to the tower at that spot.

const TILE := 8
const SPIN_SLOWDOWN := 200.0  # how fast the spin after a launch dies out
const TOWER_LAYER := 10      # physics layer of the tiles the player touches
const BODY_LAYER := 11       # physics layer of the tiles RigidBody2Ds touch
const BODY_FRONT := 0.6      # part of the radius where the player can touch a RigidBody2D
const EDGE_ROOM := 16.0      # how far past the edge a stuck thing goes before it is put away
const THING_SHADER := preload("res://Assets/Shaders/cylinder_thing.gdshader")
const FAR_AWAY := 100000.0   # things on the back of the tower wait up here, so they can't hit anyone
const EDGE := 0.95           # past this part of the radius the squash gets extreme, so it is simplified
const CENTER_SPEED := 60.0   # how fast someone who landed off center is carried to the middle

@export_range(16, 512) var tiles_around := 48:
	set(value):
		tiles_around = value
@export_range(4, 256) var tiles_high := 20:
	set(value):
		tiles_high = value

@export var show_guides := true   # the helper lines in the editor

@onready var strip: SubViewport = $Strip             # picture of the solid tiles
@onready var wall_strip: SubViewport = $WallStrip    # picture of the background tiles
@onready var face: ColorRect = $Face

var scroll := 0.0            # how many pixels the tower has turned
var riding := false          # true from landing on the tower until landing somewhere else

var _old_scroll := 0.0
var _shown_scroll := INF
var _off_center := 0.0       # how far from the middle the rider still is
var _squash := 0.0           # extra shift the solid layers have right now, see _squash_at()
var _is_solid := false       # can the player touch the tower right now?
var _was_near := false
var _spin := 0.0             # pixels per second the tower turns by itself
var _thrown := false         # true from throw_off() until the player lands on something else
var _solid: Array[Dictionary] = []   # solid layers for the player, and their x when scroll is 0
var _body_solid: Array[Dictionary] = []   # the same for RigidBody2Ds
var _stuck: Array[Dictionary] = []   # things stuck to the tower and their flat position
var _bodies: Array[Dictionary] = []
var _body_scroll := 0.0


func _ready() -> void:
	if Engine.is_editor_hint():
		face.hide()
		_add_guides()
		return
	process_physics_priority = 100   # run after the player has moved
	add_to_group("persist_state")    # RoomState remembers how far it was turned
	_build()


# Width of the flat strip = distance once around the tower
func around() -> float:
	return float(tiles_around * TILE)


func radius() -> float:
	return around() / TAU


# Lets go of the player: the tower isn't solid for him until he lands on the ground.
# Whoever calls this also has to push him away (see cylinder_jelly.gd).
# push = the sideways speed he got. The tower spins the other way, like it kicked him off.
func throw_off(push := 0.0) -> void:
	_thrown = true
	_spin = push   # a growing scroll moves the tiles left, so a push to the right needs no minus
	riding = false


func save_state() -> Dictionary:
	return {"scroll": scroll}


func load_state(d: Dictionary) -> void:
	scroll = d.get("scroll", 0.0)
	_old_scroll = scroll
	_body_scroll = scroll


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_old_scroll = scroll
	if riding:
		_spin = 0.0   # someone is standing on it again
	scroll += _spin * delta
	_spin = move_toward(_spin, 0.0, SPIN_SLOWDOWN * delta)
	_move_with_player(delta)
	_place_stuck()
	_place_bodies()


func _move_with_player(delta: float) -> void:
	var player := get_tree().get_first_node_in_group("player") as CharacterBody2D
	if player == null:
		return

	if _thrown and player.is_on_floor():
		_thrown = false

	var offset := player.global_position.x - global_position.x
	_update_solid(player, absf(offset) < radius())

	# In the air nothing changes, so a jump between two ledges keeps turning the tower
	if player.is_on_floor() and not _thrown:
		var on_tower := _stands_on_tower(player)
		if on_tower and not riding:
			_off_center = offset
		riding = on_tower

	if riding:
		_off_center = move_toward(_off_center, 0.0, CENTER_SPEED * delta)
		_turn(player)
		offset = _off_center

	if _was_near:
		var squash := _squash_at(offset)
		if riding:
			scroll += _squash - squash   # keep the same tile under the player's feet
		_squash = squash
		_place_layers()


# Runs every physics frame while the player is on the tower.
func _turn(player: CharacterBody2D) -> void:
	var middle := global_position.x + _off_center
	var walked := player.global_position.x - middle   # + = went right, - = went left
	player.global_position.x -= walked   # put the player back in the middle
	scroll += walked                     # and turn the tower by the same distance


# The screen can refresh more often than physics runs, so blend between the last two steps
func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		_update_guides()
		return
	var blend := Engine.get_physics_interpolation_fraction()
	for item in _stuck:
		item.material.set_shader_parameter("drawn_x", lerpf(item.old_drawn, item.drawn, blend))
		item.material.set_shader_parameter("flat_x", lerpf(item.old_flat, item.flat, blend))

	var now := lerpf(_old_scroll, scroll, blend)
	if now == _shown_scroll:
		return
	_shown_scroll = now
	face.material.set_shader_parameter("center", fposmod(now / around() + 0.5, 1.0))


func _stands_on_tower(player: CharacterBody2D) -> bool:
	var hit := KinematicCollision2D.new()
	if not player.test_move(player.global_transform, Vector2(0, 2), hit):
		return false
	return is_ancestor_of(hit.get_collider())   # the tiles, or something standing on the tower


func _set_solid_for(player: CharacterBody2D, value: bool) -> void:
	player.set_collision_mask_value(TOWER_LAYER, value)
	var head_check := player.get_node_or_null("CollisionCheck") as ShapeCast2D
	if head_check:
		head_check.set_collision_mask_value(TOWER_LAYER, value)


# The whole visible front is solid. If the player is already inside a tile when he gets there,
# wait until he is out of it. Otherwise the physics would shove him out.
func _update_solid(player: CharacterBody2D, near: bool) -> void:
	if not near or _thrown:
		_is_solid = false
	elif not _is_solid and _was_near:   # one step later, so the layers are in place
		_is_solid = not _inside_tile(player)
	_was_near = near
	_set_solid_for(player, _is_solid)


func _inside_tile(player: CharacterBody2D) -> bool:
	var query := PhysicsShapeQueryParameters2D.new()
	query.collision_mask = 1 << (TOWER_LAYER - 1)
	for c in player.get_children():
		if c is CollisionShape2D and not c.disabled:
			query.shape = c.shape
			query.transform = c.global_transform.scaled_local(Vector2(0.9, 0.9))
			if not get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
				return true
	return false


# The shader squashes tiles near the edge, but the solid layers are flat. This is how far a flat
# layer has to shift so the tile drawn at `offset` is also the tile the player touches there.
# 0 in the middle, bigger toward the edges.
func _squash_at(offset: float) -> float:
	var x := offset / radius()
	var inner := clampf(x, -EDGE, EDGE)
	var angle := asin(inner) + (x - inner) / sqrt(1.0 - EDGE * EDGE)
	return angle * radius() - offset


func _place_layers() -> void:
	_slide_layers(_solid, scroll + _squash)


func _slide_layers(list: Array[Dictionary], amount: float) -> void:
	var turned := wrapf(amount, -around() / 2.0, around() / 2.0)
	for s in list:
		s.layer.position.x = s.x - turned


# =====================================================================
# Other things on the tower
# =====================================================================
# Distance along the tiles from the middle of the front, always the short way around
func _from_front(flat_x: float) -> float:
	return wrapf(flat_x - scroll, -around() / 2.0, around() / 2.0)


func _place_stuck() -> void:
	for i in range(_stuck.size() - 1, -1, -1):
		var item := _stuck[i]
		if not is_instance_valid(item.node):   # picked up or destroyed
			_stuck.remove_at(i)
			continue
		var node: Node2D = item.node
		var distance := _from_front(item.home.x)
		var quarter := around() / 4.0   # a quarter turn away = right at the edge
		var behind := absf(distance) > quarter + EDGE_ROOM
		var drawn := sin(clampf(distance, -quarter, quarter) / radius()) * radius()
		node.position = Vector2(drawn, item.home.y - (FAR_AWAY if behind else 0.0))

		item.old_drawn = item.drawn
		item.old_flat = item.flat
		item.drawn = drawn
		item.flat = distance
		if behind != item.behind:
			item.behind = behind
			item.old_drawn = drawn
			item.old_flat = distance
			node.reset_physics_interpolation()   # jump there, don't glide


# RigidBody2Ds move on flat tiles that slide with the tower. The shader bends their picture around it.
func _place_bodies() -> void:
	var turned := scroll - _body_scroll
	_body_scroll = scroll
	if _bodies.is_empty():
		return
	_slide_layers(_body_solid, scroll)

	for i in range(_bodies.size() - 1, -1, -1):
		var item := _bodies[i]
		if not is_instance_valid(item.node):
			_bodies.remove_at(i)
			continue
		var body: RigidBody2D = item.node
		var distance := wrapf(body.position.x - turned, -around() / 2.0, around() / 2.0)
		_move_body(body, distance)

		if body.position.y > -item.height:   # fell off the tower: from now on a normal body in the room
			_move_body(body, sin(distance / radius()) * radius())
			body.collision_layer = item.layer
			body.collision_mask = item.mask
			_set_look(body, null)
			_bodies.remove_at(i)
			continue

		# Away from the middle the picture and the body are too far apart to touch
		var near := absf(distance) < radius() * BODY_FRONT
		var tower_bit := 1 << (BODY_LAYER - 1)
		body.collision_layer = (item.layer if near else 0) | tower_bit
		body.collision_mask = (item.mask if near else 0) | tower_bit


# A resting RigidBody2D is asleep and ignores changes to its position, so tell the physics server directly
func _move_body(body: RigidBody2D, x: float) -> void:
	if is_equal_approx(body.position.x, x):
		return
	var where := body.global_transform
	where.origin = to_global(Vector2(x, body.position.y))
	PhysicsServer2D.body_set_state(body.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, where)


# Puts the bending shader on everything the thing draws. null gives it its own look back.
# Things with their own collision inside (like a bullet) are left alone, so they fly straight.
func _set_look(thing: CanvasItem, look: ShaderMaterial) -> void:
	if thing.is_in_group("void_fx"):
		return
	var used: Material = look if look else thing.material
	# Through RenderingServer, so the thing's own material setting stays untouched
	RenderingServer.canvas_item_set_material(thing.get_canvas_item(), used.get_rid() if used else RID())
	for c in thing.get_children():
		if c is CanvasItem and not c is CollisionObject2D:
			_set_look(c, look)


func _make_look() -> ShaderMaterial:
	var look := ShaderMaterial.new()
	look.shader = THING_SHADER
	look.set_shader_parameter("tower", global_position)
	look.set_shader_parameter("radius", radius())
	look.set_shader_parameter("face_size", face.size)
	for setting in ["edge_shadow", "shadow_color"]:
		var value = face.material.get_shader_parameter(setting)
		if value != null:
			look.set_shader_parameter(setting, value)
	return look


# =====================================================================
# Setup
# =====================================================================
func _build() -> void:
	var size := Vector2(around(), tiles_high * TILE)
	strip.size = Vector2i(size)
	wall_strip.size = Vector2i(size)

	face.size = Vector2(roundf(radius() * 2.0), size.y)   # whole pixels, so the dither lines up
	face.position = Vector2(-face.size.x / 2.0, -size.y)
	face.material.set_shader_parameter("face_size", face.size)
	face.material.set_shader_parameter("radius", radius())
	face.material.set_shader_parameter("level_tex", strip.get_texture())
	face.material.set_shader_parameter("wall_tex", wall_strip.get_texture())

	var layers: Array[TileMapLayer] = []
	for c in get_children():
		if c is TileMapLayer:
			layers.append(c)

	_collect_things()

	for layer in layers:
		# Background tiles have no collision. They go on the inner cylinder.
		var is_wall := layer.tile_set.get_physics_layers_count() == 0

		# Picture for the shader
		var picture := layer.duplicate() as TileMapLayer
		picture.collision_enabled = false
		picture.position += Vector2(size.x / 2.0, size.y)
		(wall_strip if is_wall else strip).add_child(picture)

		if not is_wall:
			_add_solid(layer, TOWER_LAYER, _solid)
			if not _bodies.is_empty():
				_add_solid(layer, BODY_LAYER, _body_solid)
		layer.enabled = false   # the copies do the work from here


# Invisible copies of a layer on one physics layer: the strip itself, plus one on each side
# so the loop has no gap where the strip ends
func _add_solid(layer: TileMapLayer, physics_layer: int, list: Array[Dictionary]) -> void:
	var tiles := layer.tile_set.duplicate(true) as TileSet
	for i in tiles.get_physics_layers_count():
		tiles.set_physics_layer_collision_layer(i, 1 << (physics_layer - 1))
		tiles.set_physics_layer_collision_mask(i, 0)
	for side: float in [-1.0, 0.0, 1.0]:
		var copy := layer.duplicate() as TileMapLayer
		copy.tile_set = tiles
		copy.position.x += side * around()
		copy.hide()
		add_child(copy)
		list.append({"layer": copy, "x": copy.position.x})


func _collect_things() -> void:
	var body_look := _make_look()   # bodies are already at their flat position, so they can share one
	for c in get_children():
		if c is RigidBody2D:
			_set_look(c, body_look)
			_bodies.append({"node": c, "layer": c.collision_layer, "mask": c.collision_mask,
				"height": _half_height(c) + 2.0, "look": body_look})
		elif c is Node2D and not c is TileMapLayer:
			var look := _make_look()
			_set_look(c, look)
			_stuck.append({"node": c, "home": c.position, "behind": false, "material": look,
				"drawn": 0.0, "flat": 0.0, "old_drawn": 0.0, "old_flat": 0.0})


# From the middle of a body down to its lowest point
func _half_height(body: RigidBody2D) -> float:
	var lowest := 0.0
	for c in body.get_children():
		if c is CollisionShape2D and c.shape:
			lowest = maxf(lowest, c.position.y + c.shape.get_rect().end.y)
	return lowest


# =====================================================================
# Editor guides (never shown in the game)
# =====================================================================
const GUIDE_BOX := Color.ORANGE
const GUIDE_TOWER := Color.CYAN
const GUIDE_JUMP := Color(0.5, 1.0, 0.5, 0.6)
const GUIDE_LAUNCH := Color.MAGENTA
const GUIDE_BACK := Color(0.0, 0.0, 0.0, 0.35)

var _guide: Node2D = null
var _guide_state := []


func _add_guides() -> void:
	_guide = Node2D.new()
	_guide.z_index = 100   # on top of the tiles
	_guide.draw.connect(_draw_guides)
	add_child(_guide, false, INTERNAL_MODE_BACK)   # internal = not saved in the scene


# Redraws only when something changed
func _update_guides() -> void:
	if _guide == null or Engine.get_process_frames() % 20 != 0:   # a few times per second is enough
		return
	var state := [show_guides, tiles_around, tiles_high]
	for c in get_children():
		if c is TileMapLayer:
			state.append([c.position, c.get_used_cells().size(), c.get_used_rect()])
		elif c is Node2D:
			state.append([c.position, c.get("side_speed"), c.get("launch_speed"), c.get("side_time")])
	if state != _guide_state:
		_guide_state = state
		_guide.queue_redraw()
		update_configuration_warnings()


func _draw_guides() -> void:
	if not show_guides:
		return
	var h := float(tiles_high * TILE)
	var half := around() / 2.0
	var quarter := around() / 4.0

	# The back half, darker
	_guide.draw_rect(Rect2(-half, -h, quarter, h), GUIDE_BACK)
	_guide.draw_rect(Rect2(quarter, -h, quarter, h), GUIDE_BACK)
	_guide_text("BACK", Vector2(-half + 2.0, -h - 3.0), GUIDE_BOX)
	_guide_text("BACK", Vector2(quarter + 2.0, -h - 3.0), GUIDE_BOX)
	_guide_text("FRONT when the room starts", Vector2(-quarter + 2.0, -h - 3.0), GUIDE_BOX)

	# Everything has to be inside this box. Its left and right side are the same place.
	_guide.draw_rect(Rect2(-half, -h, around(), h), GUIDE_BOX, false, 1.0)
	_guide.draw_line(Vector2(-quarter, -h), Vector2(-quarter, 0), GUIDE_BOX, 1.0)
	_guide.draw_line(Vector2(quarter, -h), Vector2(quarter, 0), GUIDE_BOX, 1.0)
	_guide_text("Paint inside the box (%d x %d tiles). The left and right side connect." % [tiles_around, tiles_high],
		Vector2(-half, 8.0), GUIDE_BOX)

	# How wide the tower is in the game
	for x: float in [-radius(), radius()]:
		_guide.draw_dashed_line(Vector2(x, -h), Vector2(x, 0), GUIDE_TOWER, 1.0, 4.0)
	_guide_text("Blue: how wide the tower looks in the game", Vector2(-half, 15.0), GUIDE_TOWER)

	# One line per jump
	var jump := _jump_tiles()
	if jump > 0:
		var count := 1
		for up in range(jump, tiles_high + 1, jump):
			_guide.draw_dashed_line(Vector2(-half, -up * TILE), Vector2(half, -up * TILE), GUIDE_JUMP, 1.0, 2.0)
			_guide_text(str(count), Vector2(-half - 6.0, -up * TILE + 2.0), GUIDE_JUMP)
			count += 1
		_guide_text("Green: highest jump, %d tiles up from the line below" % jump, Vector2(-half, 22.0), GUIDE_JUMP)

	var has_jelly := false
	for c in get_children():
		if c is Node2D and c.get("side_speed") != null and c.get("launch_speed") != null:
			_draw_launch(c)
			has_jelly = true
	if has_jelly:
		_guide_text("Pink: where a jelly throws the player (the X is the ground)", Vector2(-half, 29.0), GUIDE_LAUNCH)


# The path of a launch, from the jelly down to the bottom of the tower
func _draw_launch(jelly: Node2D) -> void:
	var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")
	var points: PackedVector2Array = []
	var t := 0.0
	while t < 5.0:
		var at := jelly.position + Vector2(jelly.side_speed * t, jelly.launch_speed * t + gravity * t * t / 2.0)
		if at.y > 0.0:
			break
		points.append(at)
		t += 1.0 / 60.0
	if points.size() < 2:
		return
	_guide.draw_polyline(points, GUIDE_LAUNCH, 1.0)
	var end := points[-1]
	_guide.draw_line(end + Vector2(-3, -3), end + Vector2(3, 3), GUIDE_LAUNCH, 1.0)
	_guide.draw_line(end + Vector2(-3, 3), end + Vector2(3, -3), GUIDE_LAUNCH, 1.0)


# Whole tiles the player can jump up, from the numbers in player.gd
func _jump_tiles() -> int:
	var speed: float = load("res://Scenes/Player/player.gd").get_script_constant_map().get("JUMP_VELOCITY", 0.0)
	var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")
	return int(speed * speed / (2.0 * gravity) / TILE)


func _guide_text(text: String, at: Vector2, color: Color) -> void:
	# Big font drawn small, so it stays sharp when you zoom in
	_guide.draw_set_transform(at, 0.0, Vector2(0.15, 0.15))
	_guide.draw_string(ThemeDB.fallback_font, Vector2.ZERO, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 40, color)
	_guide.draw_set_transform(Vector2.ZERO)


# The yellow triangle next to the node in the scene tree
func _get_configuration_warnings() -> PackedStringArray:
	var warnings: PackedStringArray = []
	var box := Rect2(-around() / 2.0, -tiles_high * TILE, around(), tiles_high * TILE)
	var has_tiles := false
	for c in get_children():
		if c is TileMapLayer:
			has_tiles = true
			if c.tile_set == null:
				continue
			var cell := Vector2(c.tile_set.tile_size)
			var outside := 0
			for at in c.get_used_cells():
				if not box.grow(0.1).encloses(Rect2(c.position + Vector2(at) * cell, cell)):
					outside += 1
			if outside > 0:
				warnings.append("%s has %d tiles outside the orange box. In the game you can't see them, but they are still solid." % [c.name, outside])
		elif c is Node2D and absf(c.position.x) > around() / 2.0:
			warnings.append("%s is outside the orange box, so it shows up on the other side of it." % c.name)
	if not has_tiles:
		warnings.append("Add a Tiles or Background layer as a child and paint inside the orange box.")
	return warnings
