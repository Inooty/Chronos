extends Node2D

signal closed

@export_file("*.tscn") var main_menu: String

# Set by the checkpoint that opens this menu
var place_name := "Checkpoint"
var save_position := Vector2.ZERO

var _confirm_slot := 0         # slot waiting for a second click before overwriting
var _confirm_delete := false   # true after the first click on Delete All Saves

@onready var _slots: Array[Button] = [
	$Options/VBoxContainer/Slot1,
	$Options/VBoxContainer/Slot2,
	$Options/VBoxContainer/Slot3,
]
@onready var _delete_button: Button = $"Options/VBoxContainer2/Delete All Saves"
@onready var _quit_button: Button = $Options/VBoxContainer2/QuitMenu
@onready var _continue_button: Button = $Options/VBoxContainer2/QuitMenu2


func _ready() -> void:
	for i in _slots.size():
		_slots[i].pressed.connect(_on_slot_pressed.bind(i + 1))
	_delete_button.pressed.connect(_on_delete_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	_continue_button.pressed.connect(_close)

	# Keep every button the same size in every state
	var buttons: Array[Button] = [_delete_button, _quit_button, _continue_button]
	buttons.append_array(_slots)
	for button in buttons:
		button.autowrap_mode = TextServer.AUTOWRAP_OFF
		button.clip_text = true
		button.focus_mode = Control.FOCUS_NONE   # no highlight left behind after a click
		_fix_highlight(button)

	_update_text()


# Gives the hover and pressed styles the same spacing as the normal style, so
# the button never grows and the text never moves. The highlight is drawn
# slightly outside the button instead.
func _fix_highlight(button: Button) -> void:
	var normal := button.get_theme_stylebox("normal")
	for state in ["hover", "pressed", "hover_pressed"]:
		var style: StyleBox = button.get_theme_stylebox(state).duplicate()
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			style.set_content_margin(side, normal.get_margin(side))
			if style is StyleBoxTexture:
				var sideways: bool = side == SIDE_LEFT or side == SIDE_RIGHT
				style.set_expand_margin(side, 2.0 if sideways else 1.0)
		button.add_theme_stylebox_override(state, style)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()


func _on_slot_pressed(slot: int) -> void:
	_confirm_delete = false

	# Ask before replacing a save from a different playthrough
	var other_save := SaveManager.has_save(slot) and slot != SaveManager.current_slot
	if other_save and _confirm_slot != slot:
		_confirm_slot = slot
		_update_text()
		return

	_confirm_slot = 0
	var old_slot := SaveManager.current_slot
	SaveManager.current_slot = slot
	if SaveManager.save_game(save_position, place_name):
		_update_text()
	else:
		SaveManager.current_slot = old_slot
		_update_text()
		_slots[slot - 1].text = "Save failed"


func _on_delete_pressed() -> void:
	_confirm_slot = 0
	if _confirm_delete:
		for slot in range(1, SaveManager.SLOT_COUNT + 1):
			SaveManager.delete_slot(slot)
	_confirm_delete = not _confirm_delete
	_update_text()


func _on_quit_pressed() -> void:
	if main_menu == "":
		push_error("Save menu: set Main Menu in the Inspector")
		return
	_close()   # unpauses the game first
	SaveManager.quit_to_menu(main_menu)


func _update_text() -> void:
	_delete_button.text = "Are You Sure?" if _confirm_delete else "Delete All Saves"
	for i in _slots.size():
		var slot := i + 1
		var save := SaveManager.read_slot(slot)
		if slot == _confirm_slot:
			_slots[i].text = "Slot %d - Overwrite?" % slot
		elif save:
			_slots[i].text = "Slot %d - %s" % [slot, save.checkpoint_name]
		else:
			_slots[i].text = "Slot %d - Empty" % slot


func _close() -> void:
	closed.emit()
