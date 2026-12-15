extends Node
## Глобальный узел (Autoload): звуки, состояние сонара и конец игры.

signal sound_emitted(origin: Vector3, radius: float, loudness: float)
signal player_died(reason: String)

var game_over: bool = false
var sonar_active: bool = false
var sonar_origin: Vector3 = Vector3.ZERO
var sonar_radius: float = 0.0
var sonar_pulse_id: int = 0


func _ready() -> void:
	# Управление задаём кодом — физические клавиши, работает и на русской раскладке.
	_add_key("move_forward", KEY_W)
	_add_key("move_backward", KEY_S)
	_add_key("move_left", KEY_A)
	_add_key("move_right", KEY_D)
	_add_key("sprint", KEY_SHIFT)
	_add_key("sonar", KEY_Q)
	_add_mouse("sonar", MOUSE_BUTTON_LEFT)
	_add_key("interact", KEY_E)


func reset() -> void:
	game_over = false
	sonar_active = false
	sonar_radius = 0.0


func _add_key(action: StringName, key: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev: InputEventKey = InputEventKey.new()
	ev.physical_keycode = key
	InputMap.action_add_event(action, ev)


func _add_mouse(action: StringName, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
