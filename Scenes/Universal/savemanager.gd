extends Node

const SAVE_DIR := "user://saves/"
const LAST_FILE := "user://saves/last.cfg"
const SLOT_COUNT := 3

# New game: the menu fades into this color, the first room is heard behind it, then it shows up
const INTRO_FADE := 1.5                 # seconds the menu takes to fade away
const INTRO_LEAD := 3.4                 # seconds of snoring before the picture
const INTRO_COLOR := Color("#ebece0")   # the background color of a room with a Day node

var current_slot := 0         # slot being played (0 = none)
var last_slot := 0            # most recently used save, for the Continue button
var playtime := 0.0
var playing := false          # false in menus, so playtime does not count there
var checkpoint_scene := ""    # room of the last checkpoint touched ("" = none yet)
var checkpoint_pos := Vector2.ZERO
var health := 0.0             # the player's health in every room (0 = the next player starts full)
var inventory: inv = null     # the live inventory, shared by every room


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	_read_last()


func _process(delta: float) -> void:
	if playing:
		playtime += delta


# --- Starting, saving and loading ---

# An old save in this slot is kept until the first checkpoint overwrites it.
func new_game(slot: int, first_scene: String) -> void:
	if RoomManager.transitioning:
		return
	current_slot = slot
	playtime = 0.0
	checkpoint_scene = ""
	RoomState.rooms = {}
	RoomState.suppress_capture = true
	GameState.flags = {}
	health = 0.0
	inventory = null   # the grid fills this with the starting items
	_refresh_grids()
	playing = true
	RoomManager.change_room(first_scene, &"", 0.66, null, INTRO_FADE, INTRO_COLOR, INTRO_LEAD)


# Dying brings the player back here. Checkpoints call this when touched, no saving needed.
func set_checkpoint(scene_path: String, pos: Vector2) -> void:
	checkpoint_scene = scene_path
	checkpoint_pos = pos


func save_game(pos: Vector2, place_name: String) -> bool:
	if current_slot <= 0:
		push_warning("SaveManager: no slot selected, start with new_game() or load_game()")
		return false
	if RoomManager.transitioning:
		return false

	RoomState.capture()
	var s := SaveData.new()
	s.scene_path = get_tree().current_scene.scene_file_path
	s.position = pos
	s.playtime = playtime
	s.health = health
	s.checkpoint_name = place_name
	s.rooms = RoomState.rooms.duplicate(true)
	s.flags = GameState.flags.duplicate(true)
	s.inventory = _inventory_to_paths()

	var err := ResourceSaver.save(s, _path(current_slot))
	if err != OK:
		push_error("Save failed: %s" % error_string(err))
		return false
	set_checkpoint(s.scene_path, pos)
	_set_last(current_slot)
	return true


func load_game(slot: int) -> bool:
	if RoomManager.transitioning:
		return false
	var s := read_slot(slot)
	if s == null or not ResourceLoader.exists(s.scene_path):
		return false
	current_slot = slot
	playtime = s.playtime
	health = s.health
	set_checkpoint(s.scene_path, s.position)
	RoomState.rooms = s.rooms.duplicate(true)
	RoomState.suppress_capture = true
	GameState.flags = s.flags.duplicate(true)
	inventory = _paths_to_inventory(s.inventory)
	_refresh_grids()
	_set_last(slot)
	playing = true
	RoomManager.change_room(s.scene_path, &"", 0.66, s.position)
	return true


# For the Continue button: loads the most recent save.
func continue_last() -> bool:
	return load_game(last_slot)


# Sends the player to their last checkpoint, keeping current progress.
# Returns false if there is none.
func respawn() -> bool:
	if checkpoint_scene == "" or RoomManager.transitioning:
		return false
	RoomManager.change_room(checkpoint_scene, &"", 0.66, checkpoint_pos)
	return true


func quit_to_menu(menu_scene: String) -> void:
	if RoomManager.transitioning:
		return
	playing = false
	RoomManager.change_room(menu_scene)


# --- Slot info for menus ---

func has_save(slot: int) -> bool:
	return slot > 0 and FileAccess.file_exists(_path(slot))


# Returns null if the slot is empty.
func read_slot(slot: int) -> SaveData:
	if not has_save(slot):
		return null
	return ResourceLoader.load(_path(slot), "", ResourceLoader.CACHE_MODE_IGNORE) as SaveData


func delete_slot(slot: int) -> void:
	if not has_save(slot):
		return
	DirAccess.remove_absolute(_path(slot))
	if slot == last_slot:
		_set_last(0)


# --- Internal ---

func _refresh_grids() -> void:
	get_tree().call_group("inventory_grid", "use_saved_inventory")


func _inventory_to_paths() -> Array[String]:
	var paths: Array[String] = []
	if inventory == null:
		return paths
	for item in inventory.items:
		if item == null:
			paths.append("")
			continue
		if item.resource_path == "" or item.resource_path.contains("::"):
			push_warning("SaveManager: item '%s' is not its own .tres file, so it was not saved" % item.name)
			paths.append("")
			continue
		paths.append(item.resource_path)
	return paths


func _paths_to_inventory(paths: Array[String]) -> inv:
	var result := inv.new()
	result.items.clear()
	for path in paths:
		var item: InvItem = null
		if path != "":
			if ResourceLoader.exists(path):
				item = load(path) as InvItem
			else:
				push_warning("SaveManager: saved item '%s' no longer exists" % path)
		result.items.append(item)
	return result


func _path(slot: int) -> String:
	return "%sslot%d.tres" % [SAVE_DIR, slot]


func _set_last(slot: int) -> void:
	last_slot = slot
	var cfg := ConfigFile.new()
	cfg.set_value("last", "slot", slot)
	cfg.save(LAST_FILE)


func _read_last() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(LAST_FILE) == OK:
		last_slot = cfg.get_value("last", "slot", 0)
