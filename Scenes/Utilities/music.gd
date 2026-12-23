extends Node
 
signal music_stopped
 
@export var song: AudioStream
@export_range(-40.0, 6.0) var volume_db := 0.0
@export var fade_time := 1.0
@export var bus := "Master"
 
static var current_song: AudioStream
static var player: AudioStreamPlayer
static var fade_tween: Tween
 
func _ready() -> void:
	if song == null:
		return
 
	if player == null or not is_instance_valid(player):
		player = AudioStreamPlayer.new()
		player.bus = bus
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		# The actual AudioStreamPlayer must be in the group, not this script's Node,
		# otherwise fade_out_music() in the player script never finds it.
		player.add_to_group("music")
		get_tree().root.add_child.call_deferred(player)
 
	await get_tree().process_frame
 
	if current_song == song and player.playing:
		_fade_to(volume_db, fade_time)
		return
 
	current_song = song
	player.stream = song
	player.volume_db = -40.0
	player.play()
	_fade_to(volume_db, fade_time)
 
	if player.stream is AudioStreamWAV:
		var wav := player.stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = wav.get_length() * wav.mix_rate
 
 
func stop_music(time: float = -1.0) -> void:
	if time < 0.0:
		time = fade_time
 
	if player == null or not is_instance_valid(player) or not player.playing:
		music_stopped.emit.call_deferred()
		return
 
	var stopping := current_song
	if time > 0.0:
		_fade_to(-40.0, time)
		await get_tree().create_timer(time).timeout
 
	if is_instance_valid(player) and current_song == stopping:
		player.stop()
		current_song = null
	music_stopped.emit()
 
 
static func _fade_to(db: float, time: float) -> void:
	if fade_tween and fade_tween.is_valid():
		fade_tween.kill()
	fade_tween = player.create_tween()
	fade_tween.tween_property(player, "volume_db", db, time)
