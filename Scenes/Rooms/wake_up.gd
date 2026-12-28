extends AnimationPlayer
# Plays the "awake" cutscene the first time only. While the screen is still covered, the
# player already snores, so the sound comes before the picture.

const SEEN := &"dinoroom_awake"   # stored in the save with the other flags
const SECOND_SNORE := 1.2         # where it starts in snore.ogg, in seconds

@onready var snore: AudioStreamPlayer2D = $"../AudioStreamPlayer2D3"


func _ready() -> void:
	# A checkpoint means the game is already past this, for saves made before the flag existed
	if GameState.has_flag(SEEN) or SaveManager.checkpoint_scene != "":
		return
	GameState.set_flag(SEEN)

	play("awake")
	seek(0.0, true)   # lie down asleep right now, not one frame later
	if not RoomManager.transitioning:   # the room was started on its own from the editor
		return

	pause()   # stay like that until the room shows up
	snore.play(SECOND_SNORE)
	await RoomManager.room_showing
	snore.stop()
	play("awake")
