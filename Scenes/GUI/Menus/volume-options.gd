extends NinePatchRect

# The bus names must match the Audio tab at the bottom of the editor, capitals too
const MUSIC_BUS := &"Music"
const DIALOGUE_BUS := &"Dialogue"

@onready var music_slider: HSlider = $Rows/Music/Slider
@onready var dialogue_slider: HSlider = $Rows/Dialogue/Slider


func _ready() -> void:
	# Start each slider at the volume its bus has now
	music_slider.value = AudioServer.get_bus_volume_linear(AudioServer.get_bus_index(MUSIC_BUS))
	dialogue_slider.value = AudioServer.get_bus_volume_linear(AudioServer.get_bus_index(DIALOGUE_BUS))

	# A slider sends its new value (0.0 to 1.0). bind() adds the bus name after it.
	music_slider.value_changed.connect(_on_volume_changed.bind(MUSIC_BUS))
	dialogue_slider.value_changed.connect(_on_volume_changed.bind(DIALOGUE_BUS))


func _on_volume_changed(value: float, bus_name: StringName) -> void:
	# Godot looks buses up by number, so turn the name into its number first
	var bus_number := AudioServer.get_bus_index(bus_name)
	AudioServer.set_bus_volume_linear(bus_number, value)
