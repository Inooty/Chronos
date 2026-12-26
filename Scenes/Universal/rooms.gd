extends CanvasLayer

signal room_changed(path: String)

# "fadein" goes from clear to solid, "fadeout" goes from solid to clear
const DITHER_SCENE := preload("res://Scenes/Utilities/dither.tscn")

var transitioning := false
var _dither: AnimatedSprite2D


func _ready() -> void:
	layer = 200   # above the dialogue box (100)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_dither = DITHER_SCENE.instantiate()
	_dither.centered = false
	_dither.position = Vector2.ZERO
	_dither.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_dither.hide()
	add_child(_dither)
	_dither.stop()


func change_room(path: String, spawn: StringName = &"", fade_time := 0.66, spawn_pos = null) -> void:
	if transitioning:
		return
	if not ResourceLoader.exists(path):
		push_error("RoomManager: room '%s' does not exist" % path)
		return

	transitioning = true
	_set_players_move(false)
	await _fade_to(1.0, fade_time)

	RoomState.capture()   # remember how this room looks before it is freed

	# The old room is gone one frame before the new one shows up. Without its Day node that
	# frame would flash in the night colors, so a copy of it stays until the new room is in.
	var old_day := get_tree().current_scene.find_child("Day", true, false) as CanvasLayer
	var day_copy: Node = old_day.duplicate() if old_day and old_day.visible else null

	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("RoomManager: could not load '%s' (error %d)" % [path, err])
		if day_copy:
			day_copy.free()
		await _fade_to(0.0, fade_time)
		_set_players_move(true)
		transitioning = false
		return

	if day_copy:
		add_child(day_copy)
	# The scene swap happens at the end of the frame, so wait for it
	await get_tree().scene_changed
	if day_copy:
		day_copy.free()   # right away: two Day nodes at once would recolor the screen twice
	await get_tree().process_frame
	await get_tree().process_frame

	get_tree().paused = false

	RoomState.restore()   # put the new room back the way it was left
	_set_players_move(false)   # the new player starts frozen too
	_place_player(spawn, spawn_pos)
	await _snap_camera()
	if spawn_pos is Vector2:
		await get_tree().process_frame
		Input.warp_mouse(get_viewport().get_canvas_transform() * spawn_pos)

	await _fade_to(0.0, fade_time)
	_set_players_move(true)
	transitioning = false
	room_changed.emit(path)


# alpha 1.0 covers the screen, alpha 0.0 reveals it
func _fade_to(alpha: float, time: float) -> void:
	var covering := alpha > 0.5
	_dither.animation = &"fadein" if covering else &"fadeout"
	_dither.frame = 0

	# Stretch to fill the screen
	var tex := _dither.sprite_frames.get_frame_texture(_dither.animation, 0)
	var fit := get_viewport().get_visible_rect().size / tex.get_size()
	_dither.scale = Vector2.ONE * maxf(1.0, ceilf(maxf(fit.x, fit.y))) * 3.0
	_dither.show()

	var last := _dither.sprite_frames.get_frame_count(_dither.animation) - 1
	if time > 0.0:
		var t := create_tween()
		t.tween_property(_dither, "frame", last, time).from(0)
		await t.finished
	_dither.frame = last

	if not covering:
		_dither.hide()


func _place_player(spawn: StringName, spawn_pos = null) -> void:
	if spawn_pos is Vector2:
		for p in get_tree().get_nodes_in_group("player"):
			p.global_position = spawn_pos
		return
	if spawn == &"":
		return
	var marker := get_tree().current_scene.find_child(String(spawn), true, false) as Node2D
	if marker == null:
		push_warning("RoomManager: no spawn marker named '%s' in the new room" % spawn)
		return
	for p in get_tree().get_nodes_in_group("player"):
		p.global_position = marker.global_position


# Puts the camera straight on the player, so it doesn't slide over from their old spot
func _snap_camera() -> void:
	for p in get_tree().get_nodes_in_group("player"):
		p.reset_physics_interpolation()
	# The camera only follows during physics frames. Before the next one it still aims at the old spot.
	await get_tree().physics_frame
	await get_tree().physics_frame
	var cam := get_viewport().get_camera_2d()
	if cam:
		cam.align()
		cam.reset_smoothing()
		cam.reset_physics_interpolation()
	await get_tree().process_frame


func _set_players_move(value: bool) -> void:
	for p in get_tree().get_nodes_in_group("player"):
		if "move" in p:
			p.move = value
