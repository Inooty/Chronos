extends Button

@export var slot := 1
@export_file("*.tscn") var first_scene: String

func _ready():
	autowrap_mode = TextServer.AUTOWRAP_OFF
	clip_text = true
	var save := SaveManager.read_slot(slot)
	if save:
		text = "Slot %d - %s" % [slot, save.checkpoint_name]
	else:
		text = "New Game"

func _pressed():
	if SaveManager.has_save(slot):
		if not SaveManager.load_game(slot):
			push_error("Could not load slot %d" % slot)
	else:
		SaveManager.new_game(slot, first_scene)
