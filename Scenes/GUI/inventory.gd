extends Node2D

signal item_clicked(index: int, item: InvItem)

@export var inventory: inv   # starting items for a new game

var slots: Array[Node] = []
var _starting_inventory: inv

func _ready() -> void:
	add_to_group("inventory_grid")
	_starting_inventory = inventory

	# Collect every child that has a Display sprite (Slot1, Slot2, ...)
	for child in get_children():
		if child.has_node("Display"):
			slots.append(child)

	# Make clicking a slot work (slots are Area2D)
	for i in slots.size():
		if slots[i] is Area2D:
			slots[i].input_event.connect(_on_slot_input.bind(i))

	use_saved_inventory()

# Uses the inventory held by SaveManager, so it survives room changes and loading
func use_saved_inventory() -> void:
	if SaveManager.inventory == null:
		var fresh := inv.new()
		if _starting_inventory:
			fresh.items = _starting_inventory.items.duplicate()
		SaveManager.inventory = fresh
	inventory = SaveManager.inventory
	update_slots()

func update_slots() -> void:
	for i in slots.size():
		var display: Sprite2D = slots[i].get_node("Display")
		var item := get_item(i)
		display.texture = item.texture if item else null

func get_item(index: int) -> InvItem:
	if index >= 0 and index < inventory.items.size():
		return inventory.items[index]
	return null

func add_item(item: InvItem) -> bool:
	# Reuse an empty spot first
	print("Adding: ", item.name, " | slots found: ", slots.size())
	for i in inventory.items.size():
		if inventory.items[i] == null:
			inventory.items[i] = item
			update_slots()
			return true
	# Otherwise add to the end, if there's a free slot
	if inventory.items.size() < slots.size():
		inventory.items.append(item)
		update_slots()
		return true
	return false  # inventory full

func remove_item(index: int) -> InvItem:
	var item := get_item(index)
	if item:
		inventory.items[index] = null
		update_slots()
	return item

func _on_slot_input(_viewport: Node, event: InputEvent, _shape_idx: int, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var item := get_item(index)
		if item:
			print("Clicked: ", item.name)
			item_clicked.emit(index, item)
