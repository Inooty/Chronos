extends CanvasLayer

signal finished

const DIALOGUE_BUTTON = preload("res://Scenes/Dialogue/button.tscn")
const NO_CAMERA := Vector2(999.999, 999.999)
const NAME_PADDING := 12.0
const TEXT_PADDING := 12.0
const BOX_SCALE := 2.0   # size of the whole box (text, name tag, arrow, buttons)
const ARROW_SOUND_PATH := "res://Assets/SFX/dialogue-complete.wav"
const ZOOM_RESTORE_TIME := 0.4
const RESUME_IDLE := true
const MAX_ANIM_WAIT := 20.0
const SOUND_SETTINGS: Array[StringName] = [&"textsoundfolder", &"textsound"]
const LINE_SETTINGS: Array[StringName] = [
	&"speaker", &"textspeed", &"textvolume", &"textpitchmin", &"textpitchmax",
	&"talk_enabled", &"talknode", &"talkanimation", &"talkidle",
	&"face_player", &"art_faces_left",
]

@onready var label: RichTextLabel = $Control/VBoxContainer/RichTextLabel
@onready var button_container: HBoxContainer = $Control/VBoxContainer/HBoxContainer
@onready var audio: AudioStreamPlayer = $AudioStreamPlayer
@onready var anim: AnimationPlayer = get_node_or_null("AnimationPlayer")
@onready var name_bg: NinePatchRect = get_node_or_null("Control/NameBG")
@onready var name_label: RichTextLabel = get_node_or_null("Control/NameLabel")
@onready var arrow: AnimatedSprite2D = find_child("FinishTriangle", true, false) as AnimatedSprite2D

var arrow_sound: AudioStreamPlayer

var dialogue: Array[DE] = []
var sets := {}
var lock_player := true
var bottom_margin := 16.0
var restore_zoom := true
var stop_animations := true
var origin: Node = null

var current_dialogue_item := 0
var next_item := true
var _finished_emitted := false
var _zoom_changed := false
var _zoom_before := Vector2.ONE
var _zoom_target := Vector2.ONE
var _zoom_hold := false
var _played_players: Array[AnimationPlayer] = []
var _played_sprites: Array[AnimatedSprite2D] = []
var _suspended_idle := {}
var _facing_sprite: Node2D = null   # sprite that follows the player during this line
var _facing_left_art := false

var _markup_cache := {}   # line text -> result of _parse_markup

static var _folder_cache: Dictionary = {}


func _ready() -> void:
	add_to_group("dialogue")

	var pad := StyleBoxEmpty.new()
	pad.content_margin_left = TEXT_PADDING
	pad.content_margin_right = TEXT_PADDING
	pad.content_margin_top = TEXT_PADDING
	pad.content_margin_bottom = TEXT_PADDING
	label.add_theme_stylebox_override("normal", pad)

	if ResourceLoader.exists(ARROW_SOUND_PATH):
		arrow_sound = AudioStreamPlayer.new()
		arrow_sound.stream = load(ARROW_SOUND_PATH)
		arrow_sound.bus = &"Dialogue"
		add_child(arrow_sound)

	hide()
	button_container.hide()
	if name_bg:
		name_bg.hide()
	if name_label:
		name_label.hide()
	if arrow:
		arrow.stop()
		arrow.hide()

	_anchor_to_bottom()
	get_viewport().size_changed.connect(_anchor_to_bottom)   # keep it in place if the window is resized


func _exit_tree() -> void:
	_emit_finished()


func _process(_delta: float) -> void:
	_update_facing()

	# Hold the zoom every frame so nothing else can reset it mid-dialogue
	if _zoom_hold:
		var zc := get_viewport().get_camera_2d()
		if zc:
			zc.zoom = _zoom_target

	if current_dialogue_item >= dialogue.size():
		_finish()
		return
	if not next_item:
		return
	next_item = false

	var i = _with_defaults(dialogue[current_dialogue_item])
	if i is DialogueFunction:
		_update_box(not i.hidebox)
		_function_resource(i)
	elif i is DialogueChoice:
		_update_box(true)
		_choice_resource(i)
	elif i is DialogueText:
		_update_box(_has_text(i))   # no text: no box
		_text_resource(i)
	elif i is DialogueJump:
		_jump_to(i.target)
		next_item = true
	else:
		push_error("Dialogue: an empty or DE resource is in the array, remove it. Skipping.")
		current_dialogue_item += 1
		next_item = true


# =====================================================================
# Lifecycle
# =====================================================================
func _emit_finished() -> void:
	if not _finished_emitted:
		_finished_emitted = true
		finished.emit()


func dismiss() -> void:
	set_process(false)
	remove_from_group("dialogue")
	_stop_line_animations()
	_restore_camera_zoom(true)
	hide()
	_emit_finished()
	queue_free()


# Plays begone (if the box is showing), unlocks the player and frees the box
func _finish() -> void:
	set_process(false)
	_hide_arrow()
	_stop_line_animations()
	_restore_camera_zoom()
	if visible and anim and anim.has_animation("begone"):
		anim.play("begone")
		await anim.animation_finished
		if not is_inside_tree():
			return
	if lock_player:
		set_players_move(true)
	_emit_finished()
	queue_free()


# Shows (with popup) or hides the box
func _update_box(show_it: bool) -> void:
	if not show_it:
		hide()
		return
	if visible:
		return
	if anim and anim.has_animation("popup"):
		anim.play("popup")
		anim.advance(0)   # first keyframe before anything is drawn, so there's no flash
	show()


func _jump_to(id: StringName) -> void:
	if id != &"" and sets.has(id):
		dialogue = sets[id]   # not assign(): that would overwrite the NPC's own lines
		current_dialogue_item = 0
	else:
		if id != &"":
			push_warning("Dialogue: no set named '%s'" % id)
		current_dialogue_item = dialogue.size()


# Waits a frame (and while the tree is paused). False if the box was removed meanwhile.
func _next_frame() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	while is_inside_tree() and not can_process():
		await tree.process_frame
	return is_inside_tree()


# True if the line has anything to type. Blank text, or only tags, counts as "no text".
func _has_text(i: DialogueLine) -> bool:
	if i.text.strip_edges() == "":
		return false
	return _parse_markup(i.text)["speeds"].size() > 0


# Returns a copy of the line where every untouched setting comes from the Dialogue Area.
# It's a copy so the line saved in the scene never changes.
func _with_defaults(item: DE) -> DE:
	if not item is DialogueLine or not item.use_area_defaults or not is_instance_valid(origin):
		return item
	var line: DialogueLine = item.duplicate()
	var untouched := DialogueLine.new()
	var settings := LINE_SETTINGS.duplicate()
	# A folder beats a single sound, so a line with either one keeps its own sound
	if line.textsoundfolder == "" and line.textsound == null:
		settings.append_array(SOUND_SETTINGS)
	for setting in settings:
		if setting in origin and line.get(setting) == untouched.get(setting):
			line.set(setting, origin.get(setting))
	return line


# Shared setup for every text/choice line
func _begin_line(i: DialogueLine) -> void:
	_hide_arrow()
	_set_speaker(i.speaker)
	audio.stream = _build_sound(i)
	audio.volume_db = i.textvolume
	_begin_facing(i)


# =====================================================================
# Facing the player
# =====================================================================
func _begin_facing(i: DialogueLine) -> void:
	_facing_sprite = null
	if not i.face_player:
		return
	# The NPC's sprite is the one that already does the talking (or the line animation)
	var path := i.talknode if not i.talknode.is_empty() else i.spritenode
	var node := _find_target(path)
	if node is AnimatedSprite2D or node is Sprite2D:
		_facing_sprite = node
		_facing_left_art = i.art_faces_left
		_update_facing()
	else:
		push_warning("Dialogue: face_player is on, but there is no sprite at path '%s'" % path)


# Runs every frame, so the NPC keeps looking if the player walks to the other side
func _update_facing() -> void:
	if not is_instance_valid(_facing_sprite):
		return
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player == null:
		return
	var distance := player.global_position.x - _facing_sprite.global_position.x
	if absf(distance) < 2.0:   # right on top of the NPC: don't flicker
		return
	# An NPC with scale.x = -1 is already mirrored, so its flip has to be the opposite
	var mirrored := _facing_sprite.global_transform.x.x < 0.0
	_facing_sprite.flip_h = (distance < 0.0) != (mirrored != _facing_left_art)


# =====================================================================
# Camera zoom
# =====================================================================
func _apply_camera_zoom(i: DialogueText) -> void:
	if i.camerazoom <= 0.0:
		return
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		push_warning("Dialogue: no Camera2D found for zoom")
		return
	if not _zoom_changed:
		_zoom_before = cam.zoom
		_zoom_changed = true
	_zoom_target = Vector2.ONE * i.camerazoom
	_zoom_hold = false
	if i.camerazoomtime <= 0.0:
		cam.zoom = _zoom_target
		_zoom_hold = true
	else:
		var tw := create_tween().set_trans(Tween.TRANS_SINE)
		tw.tween_property(cam, "zoom", _zoom_target, i.camerazoomtime)
		tw.tween_callback(func(): _zoom_hold = true)


func _restore_camera_zoom(force := false) -> void:
	if not _zoom_changed or not (force or restore_zoom):
		return
	_zoom_changed = false
	_zoom_hold = false
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var tw := cam.create_tween().set_trans(Tween.TRANS_SINE)
	tw.tween_property(cam, "zoom", _zoom_before, ZOOM_RESTORE_TIME)


# =====================================================================
# Line animations (AnimationPlayer + AnimatedSprite2D), talking animation
# =====================================================================
# Starts the animations of a line. Returns the non-looping ones so callers can wait on them.
func _play_line_animation(i: DialogueLine) -> Array:
	var waitable: Array = []

	if i.animationname != &"":
		var ap := _find_target(i.animationplayer) as AnimationPlayer
		if ap == null:
			push_warning("Dialogue: no AnimationPlayer at path '%s'" % i.animationplayer)
		elif not ap.has_animation(i.animationname):
			push_warning("Dialogue: '%s' has no animation '%s'" % [ap.name, i.animationname])
		else:
			_suspend_idle(ap)
			ap.play(i.animationname)
			if not _played_players.has(ap):
				_played_players.append(ap)
			if ap.get_animation(i.animationname).loop_mode == Animation.LOOP_NONE:
				waitable.append(ap)
				if i is DialogueText and i.persist_end:
					_persist_anim_end(ap, i)

	if i.spriteanimation != &"":
		var sprite := _get_sprite(i.spritenode, i.spriteanimation)
		if sprite:
			_suspend_idle(sprite)
			sprite.play(i.spriteanimation)
			if not _played_sprites.has(sprite):
				_played_sprites.append(sprite)
			if not sprite.sprite_frames.get_animation_loop(i.spriteanimation):
				waitable.append(sprite)

	return waitable


# Finds an AnimatedSprite2D that has the given animation (warns and returns null otherwise)
func _get_sprite(path: NodePath, anim_name: StringName) -> AnimatedSprite2D:
	var sprite := _find_target(path) as AnimatedSprite2D
	if sprite == null:
		push_warning("Dialogue: no AnimatedSprite2D at path '%s'" % path)
		return null
	if sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(anim_name):
		push_warning("Dialogue: '%s' has no sprite animation '%s'" % [sprite.name, anim_name])
		return null
	return sprite


# Talking animation: plays while the text types, also starts again after a [pause]
func _talk_start(i: DialogueLine) -> void:
	if not i.talk_enabled or i.talkanimation == &"":
		return
	var sprite := _get_sprite(i.talknode, i.talkanimation)
	if sprite == null:
		return
	_suspend_idle(sprite)
	sprite.play(i.talkanimation)
	if not _played_sprites.has(sprite):
		_played_sprites.append(sprite)


# Typing finished, was skipped or reached a [pause]: go to talkidle, or the autoplay animation if there is none
func _talk_end(i: DialogueLine) -> void:
	if not i.talk_enabled or i.talkanimation == &"":
		return
	var sprite := _find_target(i.talknode) as AnimatedSprite2D
	if sprite == null or _sprite_is_busy(sprite):
		return
	if i.talkidle != &"" and sprite.sprite_frames and sprite.sprite_frames.has_animation(i.talkidle):
		sprite.play(i.talkidle)
	else:
		_rest_sprite(sprite)


# Back to the sprite's autoplay animation. Without one, it rests on the first frame.
func _rest_sprite(sprite: AnimatedSprite2D) -> void:
	if sprite.autoplay != "" and sprite.sprite_frames.has_animation(sprite.autoplay):
		sprite.play(sprite.autoplay)
	else:
		sprite.stop()
		sprite.frame = 0
		sprite.frame_progress = 0.0


# Remembers a finished AnimationPlayer animation (used by persist_end)
func _persist_anim_end(ap: AnimationPlayer, i: DialogueText) -> void:
	var key: StringName = i.persist_key(ap)
	var anim_name: StringName = i.animationname
	while is_instance_valid(ap):
		var finished_name: StringName = await ap.animation_finished
		if finished_name == anim_name:
			GameState.set_flag(key)
			return


# Waits until the given animations finish (with a time cap so the player can't stay locked forever)
func _wait_line_animations(started: Array) -> void:
	var pending := {}
	for n in started:
		pending[n] = true
		n.animation_finished.connect(func(_a = null): pending.erase(n), CONNECT_ONE_SHOT)

	var waited := 0.0
	while not pending.is_empty():
		if waited >= MAX_ANIM_WAIT:
			push_warning("Dialogue: gave up waiting for line animations after %s seconds" % MAX_ANIM_WAIT)
			return
		for n in pending.keys():
			if not is_instance_valid(n) or (n is AnimationPlayer and not n.is_playing()):
				pending.erase(n)
		if not await _next_frame():
			return
		waited += get_process_delta_time()


# True while an AnimationPlayer plays a line animation that has an end, like an NPC walking in
func _is_playing_once(ap) -> bool:
	return is_instance_valid(ap) and ap.is_playing() and ap.current_animation != "" \
			and ap.get_animation(ap.current_animation).loop_mode == Animation.LOOP_NONE


# True while such an animation also picks the sprite's animation (it has a track for it).
# Talking and closing the box leave the sprite alone until it is over.
func _sprite_is_busy(sprite: Node) -> bool:
	for ap in _played_players:
		if not _is_playing_once(ap):
			continue
		var root: Node = ap.get_node_or_null(ap.root_node)
		var a: Animation = ap.get_animation(ap.current_animation)
		for t in a.get_track_count():
			var path := a.track_get_path(t)
			if root and path.get_concatenated_subnames() == &"animation" \
					and root.get_node_or_null(NodePath(path.get_concatenated_names())) == sprite:
				return true
	return false


# Stops looping animations. The ones with an end play until it, even after the box is gone.
func _stop_line_animations() -> void:
	if stop_animations:
		for sprite in _played_sprites:
			if is_instance_valid(sprite) and sprite.is_playing() and not _sprite_is_busy(sprite):
				_rest_sprite(sprite)
		for ap in _played_players:
			if is_instance_valid(ap) and ap.is_playing() and not _is_playing_once(ap):
				ap.seek(0.0, true)
				ap.stop()
		_resume_idle()
	_played_players.clear()
	_played_sprites.clear()
	_suspended_idle.clear()


# Pauses idle AnimationPlayers (the target itself and its sibling players) so they don't fight a line animation
func _suspend_idle(node: Node) -> void:
	var candidates: Array = []
	if node is AnimationPlayer:
		candidates.append(node)
	var parent := node.get_parent()
	if parent:
		for c in parent.get_children():
			if c is AnimationPlayer and c != node:
				candidates.append(c)

	for ap in candidates:
		if _suspended_idle.has(ap) or _played_players.has(ap):
			continue
		if ap.is_playing() and ap.current_animation != &"":
			_suspended_idle[ap] = ap.current_animation
			if ap != node:
				ap.seek(0.0, true)
				ap.stop()


func _resume_idle() -> void:
	if not RESUME_IDLE:
		return
	var unfinished: AnimationPlayer = null
	for ap in _played_players:
		if _is_playing_once(ap):
			unfinished = ap
	for ap in _suspended_idle:
		if not is_instance_valid(ap):
			continue
		if unfinished:
			unfinished.animation_finished.connect(ap.play.bind(_suspended_idle[ap]).unbind(1), CONNECT_ONE_SHOT)
		else:
			ap.play(_suspended_idle[ap])


# =====================================================================
# Finish arrow
# =====================================================================
func _show_arrow() -> void:
	if arrow == null:
		return
	arrow.show()
	arrow.play("default")
	if arrow_sound:
		arrow_sound.play()
	if anim and anim.has_animation("arrow"):
		# Same AnimationPlayer as the popup. Playing now would cut the popup off and leave the box stretched.
		if anim.is_playing() and anim.current_animation == "popup":
			anim.queue("arrow")
		else:
			anim.play("arrow")


func _hide_arrow() -> void:
	if arrow == null:
		return
	arrow.stop()
	arrow.hide()


# =====================================================================
# Markup: strips [speed] / [pause], records them per visible letter
# Returns { "text": clean bbcode, "speeds": Array[float], "pauses": Dictionary }
# =====================================================================
func _parse_markup(src: String) -> Dictionary:
	if _markup_cache.has(src):
		return _markup_cache[src]

	var out := ""
	var speeds: Array[float] = []
	var pauses := {}
	var speed := 1.0
	var pending_pause := 0.0
	var p := 0
	var n := src.length()

	while p < n:
		var chunk := src[p]
		var step := 1
		var is_letter := true

		if chunk == "[":
			var close := src.find("]", p)
			if close != -1:
				var tag := src.substr(p + 1, close - p - 1)
				chunk = "[" + tag + "]"
				step = close - p + 1
				if tag.begins_with("speed="):
					speed = _parse_speed(tag.substr(6))
					chunk = ""
					is_letter = false
				elif tag == "/speed":
					speed = 1.0
					chunk = ""
					is_letter = false
				elif tag.begins_with("pause="):
					pending_pause += tag.substr(6).to_float()
					chunk = ""
					is_letter = false
				elif tag == "lb" or tag == "rb":
					pass   # renders as one visible character
				else:
					is_letter = false   # normal BBCode, passes through

		out += chunk
		if is_letter:
			if pending_pause > 0.0:
				pauses[speeds.size()] = pending_pause
				pending_pause = 0.0
			speeds.append(speed)
		p += step

	var result := {"text": out, "speeds": speeds, "pauses": pauses}
	_markup_cache[src] = result
	return result


func _parse_speed(s: String) -> float:
	s = s.strip_edges()
	if s.ends_with("%"):
		return maxf(s.trim_suffix("%").to_float() / 100.0, 0.001)
	return maxf(s.to_float(), 0.001)


# =====================================================================
# Typewriter (Enter / Escape completes the line instantly)
# Returns false if the box was removed meanwhile.
# =====================================================================
func _reveal(i: DialogueLine) -> bool:
	var parsed := _parse_markup(i.text)
	var speeds: Array[float] = parsed["speeds"]
	var pauses: Dictionary = parsed["pauses"]

	label.visible_characters = 0
	label.text = parsed["text"]
	var total: int = label.get_total_character_count()
	var plain := label.get_parsed_text()   # read once, the text doesn't change while typing
	var timer := 0.0
	var last_pause_idx := -1

	# Wait a frame so the press that advanced to this line doesn't skip it
	if not await _next_frame():
		return false

	var talking := false
	var talker: Node = _find_target(i.talknode) if i.talk_enabled else null

	while label.visible_characters < total:
		if Input.is_action_just_pressed("interact"):
			label.visible_characters = total
			break

		var idx := label.visible_characters

		if pauses.has(idx) and last_pause_idx != idx:
			last_pause_idx = idx
			timer = -float(pauses[idx])

		var mult: float = speeds[idx] if idx < speeds.size() else 1.0
		var interval: float = 1.0 / (i.textspeed * mult)

		timer += get_process_delta_time()

		# The timer is below zero during a [pause], so the mouth stays closed until it is over
		var should_talk := timer >= 0.0 and not _sprite_is_busy(talker)
		if should_talk != talking:
			talking = should_talk
			if talking:
				_talk_start(i)
			else:
				_talk_end(i)

		var is_space := idx < plain.length() and plain[idx] == " "

		if timer >= interval or (is_space and timer >= 0.0):
			label.visible_characters += 1
			if not is_space and audio.stream:
				audio.pitch_scale = randf_range(i.textpitchmin, i.textpitchmax)
				audio.play()
			timer = 0.0
		if not await _next_frame():
			return false

	_talk_end(i)
	return true


# =====================================================================
# Function block
# =====================================================================
func _function_resource(i: DialogueFunction) -> void:
	await _run_function(i)
	if not is_inside_tree():
		return
	current_dialogue_item += 1
	next_item = true


# Paths set in the inspector are relative to the Dialogue Area (origin), so try that first
func _find_target(path: NodePath) -> Node:
	if path.is_empty():
		return null
	if origin and is_instance_valid(origin):
		var o := origin.get_node_or_null(path)
		if o:
			return o
	var n: Node = null
	if get_tree().current_scene:
		n = get_tree().current_scene.get_node_or_null(path)
	if n == null:
		n = get_node_or_null(path)
	if n == null:
		n = get_tree().root.get_node_or_null(path)
	return n


func _run_function(f: DialogueFunction) -> void:
	var target := _find_target(f.targetpath)
	if target == null:
		push_warning("Dialogue: could not find target node at path '%s'" % f.targetpath)
		return
	if not target.has_method(f.funcname):
		push_warning("Dialogue: target has no method '%s'" % f.funcname)
		return

	if f.funcarg.is_empty():
		target.call(f.funcname)
	else:
		target.callv(f.funcname, f.funcarg)

	if f.waitsignal != "":
		if target.has_signal(f.waitsignal):
			await Signal(target, f.waitsignal)
		else:
			push_warning("Dialogue: target has no signal '%s'" % f.waitsignal)


# Runs the function embedded in a DialogueText, if enabled and set to this timing
func _run_text_function(i: DialogueText, timing: int) -> void:
	if not i.use_function or i.function_call == null or i.function_timing != timing:
		return
	if i.function_call.hidebox:
		hide()
	if i.function_blocks:
		await _run_function(i.function_call)
	else:
		_run_function(i.function_call)   # fire and forget


# =====================================================================
# Choice block
# =====================================================================
func _choice_resource(i: DialogueChoice) -> void:
	_begin_line(i)
	button_container.hide()

	_play_line_animation(i)
	if not await _reveal(i):
		return
	button_container.show()

	var first_btn: Button = null
	for n in i.choicetext.size():
		var holder: Node = DIALOGUE_BUTTON.instantiate()
		var btn := holder as Button
		if btn == null:
			# Root isn't the Button (e.g. a Control), so look inside it
			var found := holder.find_children("*", "Button", true, false)
			if found.is_empty():
				push_error("Dialogue: button.tscn contains no Button node")
				holder.queue_free()
				continue
			btn = found[0]
		btn.text = i.choicetext[n]
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var f: DialogueFunction = i.choicetextcall[n] if n < i.choicetextcall.size() else null
		var jump: StringName = i.choicejump[n] if n < i.choicejump.size() else &""
		var resp: DialogueText = i.choiceresponse[n] if n < i.choiceresponse.size() else null
		btn.pressed.connect(_on_choice_pressed.bind(f, jump, resp), CONNECT_ONE_SHOT)
		button_container.add_child(holder)
		if first_btn == null:
			first_btn = btn

	if first_btn:
		first_btn.grab_focus()


func _on_choice_pressed(f: DialogueFunction, jump: StringName, response: DialogueText = null) -> void:
	button_container.hide()
	for c in button_container.get_children():
		c.queue_free()

	if f != null:
		if f.hidebox:
			hide()
		await _run_function(f)
		if not is_inside_tree():
			return

	# Optional response line: plays like any DialogueText
	if response != null:
		response = _with_defaults(response)
		_update_box(_has_text(response))
		if not await _play_text(response):
			return

	if jump != &"":
		_jump_to(jump)
	else:
		current_dialogue_item += 1
	next_item = true


# =====================================================================
# Text block
# =====================================================================
func _text_resource(i: DialogueText) -> void:
	if await _play_text(i):
		current_dialogue_item += 1
		next_item = true


# Plays one DialogueText: animations, zoom, functions, typing, waiting for Enter.
# Returns false if the box was removed meanwhile. Also used for choice responses.
func _play_text(i: DialogueText) -> bool:
	_begin_line(i)

	var cam := get_viewport().get_camera_2d()
	if cam and not i.camerapos.is_equal_approx(NO_CAMERA):
		var tween := create_tween().set_trans(Tween.TRANS_SINE)
		tween.tween_property(cam, "global_position", i.camerapos, i.cameratranstime)

	var zoomed_here := i.camerazoom > 0.0
	_apply_camera_zoom(i)
	var started := _play_line_animation(i)

	await _run_text_function(i, DialogueText.FunctionTiming.LINE_START)
	if not is_inside_tree():
		return false

	if _has_text(i):
		if not await _reveal(i):
			return false
		await _run_text_function(i, DialogueText.FunctionTiming.AFTER_TYPING)
		if not is_inside_tree():
			return false

		_show_arrow()
		while true:
			if not await _next_frame():
				return false
			if Input.is_action_just_pressed("interact"):
				break
		_hide_arrow()
	else:
		# Animation-only line: no typing, no waiting for Enter
		await _wait_line_animations(started)
		if not is_inside_tree():
			return false
		await _run_text_function(i, DialogueText.FunctionTiming.AFTER_TYPING)

	await _run_text_function(i, DialogueText.FunctionTiming.AFTER_ENTER)
	if not is_inside_tree():
		return false

	if zoomed_here and not i.camerazoomuntilend:
		_restore_camera_zoom(true)
	return true


# =====================================================================
# Layout, speaker tab, sounds, player lock
# =====================================================================
func _anchor_to_bottom() -> void:
	if not await _next_frame():   # let the layout settle
		return
	var box: Control = get_node_or_null("Control/DialogueBG")
	if box == null:
		box = $Control
	var r := box.get_global_rect()
	var vp_size := get_viewport().get_visible_rect().size
	scale = Vector2.ONE * BOX_SCALE
	offset = Vector2(
		vp_size.x / 2.0 - (r.position.x + r.size.x / 2.0) * BOX_SCALE,
		vp_size.y - bottom_margin - (r.position.y + r.size.y) * BOX_SCALE
	)


func _set_speaker(speaker: String) -> void:
	if name_bg == null or name_label == null:
		return
	var has_name := speaker != ""
	name_bg.visible = has_name
	name_label.visible = has_name
	if not has_name:
		return

	# Measure straight from the font so a stale layout can't make the name wrap
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_label.text = speaker
	var font := name_label.get_theme_font("normal_font")
	var font_size := name_label.get_theme_font_size("normal_font_size")
	var w := font.get_string_size(speaker, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	name_bg.size.x = w + NAME_PADDING * 2.0
	name_label.position.x = name_bg.position.x + NAME_PADDING
	name_label.size.x = w + 1.0


# Folder (random) wins over the single textsound
func _build_sound(i: DialogueLine) -> AudioStream:
	var streams: Array[AudioStream] = []
	if i.textsoundfolder != "":
		streams = _folder_sounds(i.textsoundfolder)
	if streams.is_empty():
		return i.textsound
	if streams.size() == 1:
		return streams[0]
	var r := AudioStreamRandomizer.new()
	for st in streams:
		r.add_stream(-1, st)
	return r


func _folder_sounds(folder: String) -> Array[AudioStream]:
	if _folder_cache.has(folder):
		return _folder_cache[folder]

	var result: Array[AudioStream] = []
	var dir := DirAccess.open(folder)
	if dir == null:
		push_warning("Dialogue: can't open sound folder '%s'" % folder)
	else:
		var seen := {}
		for f in dir.get_files():
			# Exported games list 'name.wav.import' / 'name.wav.remap', not the raw file
			var fname := f.trim_suffix(".import").trim_suffix(".remap")
			if seen.has(fname):
				continue
			if fname.get_extension().to_lower() in ["wav", "ogg", "mp3"]:
				seen[fname] = true
				var st = load(folder.path_join(fname))
				if st is AudioStream:
					result.append(st)
		if result.is_empty():
			push_warning("Dialogue: no audio files found in '%s'" % folder)

	_folder_cache[folder] = result
	return result


func set_players_move(value: bool) -> void:
	for p in get_tree().get_nodes_in_group("player"):
		if "move" in p:
			p.move = value
		else:
			push_warning("%s is in group 'player' but has no 'move' variable" % p.name)
