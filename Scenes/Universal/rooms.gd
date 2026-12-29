extends CanvasLayer

signal room_changed(path: String)
signal room_showing   # the new room is about to fade in

# "fadein" goes from clear to solid, "fadeout" goes from solid to clear
const DITHER_SCENE := preload("res://Scenes/Utilities/dither.tscn")

# The two background colors: rooms without and with a Day node
const NIGHT_COLOR := Color("2b283b")
const DAY_COLOR := Color("ebece0")

var transitioning := false
var _dither: AnimatedSprite2D
var _cover: ColorRect   # the plain color shown while a room change is on hold


func _ready() -> void:
	layer = 400   # above the dialogue box (100) and Day (300), so Day can't recolor the cover
	process_mode = Node.PROCESS_MODE_ALWAYS
	_dither = DITHER_SCENE.instantiate()
	_dither.centered = false
	_dither.position = Vector2.ZERO
	_dither.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_dither.hide()
	# The dither images are one dark color. This swaps it for any other color.
	var shader := Shader.new()
	shader.code = "shader_type canvas_item; uniform vec4 tint : source_color; void fragment() { COLOR.rgb = tint.rgb; }"
	var mat := ShaderMaterial.new()
	mat.shader = shader
	_dither.material = mat
	add_child(_dither)
	_dither.stop()

	_cover = ColorRect.new()
	_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.hide()
	add_child(_cover)


# With a hold_time the old room fades straight into hold_color over that many seconds, with the
# sound off, in place of the usual dithered fade.
# With a lead_time the new room runs that many seconds, with sound, before it is shown.
func change_room(path: String, spawn: StringName = &"", fade_time := 0.66, spawn_pos = null, hold_time := 0.0,
		hold_color := NIGHT_COLOR, lead_time := 0.0) -> void:
	if transitioning:
		return
	if not ResourceLoader.exists(path):
		push_error("RoomManager: room '%s' does not exist" % path)
		return

	transitioning = true
	_set_players_move(false)

	# The cover keeps one color the whole way, so nothing flashes between a day and a night room
	var cover_color := DAY_COLOR if _is_day() else NIGHT_COLOR
	if hold_time > 0.0:
		cover_color = hold_color
	(_dither.material as ShaderMaterial).set_shader_parameter("tint", cover_color)

	var volume := AudioServer.get_bus_volume_linear(0)   # bus 0 is Master, everything plays through it
	if hold_time > 0.0:
		# Turn the sound down quickly first. A sudden mute can click.
		create_tween().tween_method(func(v: float): AudioServer.set_bus_volume_linear(0, v), volume, 0.0, minf(fade_time, hold_time))
		await _hold(hold_time, hold_color)
		# The music player outlives the room, so without this the old song is heard for a moment
		# when the sound comes back on. The new room's Music node starts its own song.
		for m in get_tree().get_nodes_in_group("music"):
			m.stop()
		await _fade_to(1.0, 0.0)   # hidden behind the color, ready to reveal the new room
	else:
		await _fade_to(1.0, fade_time)

	RoomState.capture()   # remember how this room looks before it is freed

	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("RoomManager: could not load '%s' (error %d)" % [path, err])
		if hold_time > 0.0:
			_end_hold(volume)
		await _fade_to(0.0, fade_time)
		_set_players_move(not _dialogue_locks_player())
		transitioning = false
		return

	# The scene swap happens at the end of the frame, so wait for it
	await get_tree().scene_changed
	if hold_time > 0.0:
		_end_hold(volume)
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

	if lead_time > 0.0:
		await get_tree().create_timer(lead_time).timeout
	room_showing.emit()
	await _fade_to(0.0, fade_time)
	_set_players_move(not _dialogue_locks_player())
	transitioning = false
	room_changed.emit(path)


# True if any Day node is on. A room can have a hidden one too, so the first match isn't enough.
func _is_day() -> bool:
	for n in get_tree().current_scene.find_children("Day*", "CanvasLayer", true, false):
		if n.visible:
			return true
	return false


func _hold(time: float, color: Color) -> void:
	_cover.color = Color(color, 0.0)
	_cover.show()
	var t := create_tween()
	t.tween_property(_cover, "color", color, time)
	await t.finished


func _end_hold(volume: float) -> void:
	_cover.hide()
	AudioServer.set_bus_volume_linear(0, volume)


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


# A dialogue can start while the new room fades in. It keeps the player locked until it ends.
func _dialogue_locks_player() -> bool:
	for d in get_tree().get_nodes_in_group("dialogue"):
		if d.get("lock_player") == true:
			return true
	return false
