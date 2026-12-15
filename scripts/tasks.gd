extends Node
## 10 заданий. У каждого своя механика и точка на карте (буквы в MAP уровня).

signal message(text: String, seconds: float)
signal exit_opened

const Sfx := preload("res://scripts/sfx.gd")
const PlayerScript := preload("res://scripts/player.gd")
const LevelScript := preload("res://scripts/level.gd")

const TOTAL: int = 10
const VALVE_TIME: float = 2.5
const STEPS: int = 3
const GREEN: Color = Color(0.1, 0.7, 0.3)
const TITLES = [
	"Ключ-карта доступа — стартовый шлюз",
	"Сбросить давление на вентиле — насосный зал",
	"Настроить частоту на консоли — атриум",
	"Подключить аварийный баллон O2 — лабиринт",
	"Переключить 3 рубильника — кабельный тоннель",
	"Забрать чёрный ящик — атриум",
	"Тихо пройти зону датчика — кабельный тоннель",
	"Запустить резервный генератор — насосный зал",
	"Найти код доступа — дальний угол лабиринта",
	"Открыть выходной шлюз — северный тупик",
]

var player: PlayerScript
var level: LevelScript
var done: Array[bool] = []

var _valve_progress: float = 0.0
var _valve_noise: float = 0.0
var _console_step: int = 0
var _console_cd: float = 0.0
var _switches: int = 0
var _switch_cd: float = 0.0
var _in_sensor: bool = false
var _sensor_failed: bool = false
var _sensor_from_left: bool = true
var _sensor_progress: float = 0.0
var _generator_time: float = 0.0
var _generator_tick: float = 0.0
var _generator_pos: Vector3 = Vector3.ZERO


func _ready() -> void:
	done.resize(TOTAL)
	done.fill(false)
	GameEvents.sound_emitted.connect(_on_sound)


# ---------------- Для HUD ----------------

func count_done() -> int:
	var n: int = 0
	for d in done:
		if d:
			n += 1
	return n


func list_text() -> String:
	var lines: PackedStringArray = PackedStringArray()
	for i in TOTAL:
		var mark: String = "[x]" if done[i] else "[  ]"
		lines.append("%s %d. %s" % [mark, i + 1, TITLES[i]])
	return "\n".join(lines)


func current_goal() -> String:
	for i in TOTAL:
		if not done[i]:
			return "Цель: " + str(TITLES[i])
	return ""


## Значение 0..1 для шкалы прогресса или -1, если шкала не нужна.
func progress() -> float:
	if _valve_progress > 0.0:
		return _valve_progress / VALVE_TIME
	if _in_sensor and not done[6]:
		return 0.0 if _sensor_failed else _sensor_progress
	return -1.0


func progress_label() -> String:
	if _valve_progress > 0.0:
		return "Сброс давления…"
	if _in_sensor and _sensor_failed:
		return "ДАТЧИК: шум засечён — выйдите и пройдите заново"
	return "ДАТЧИК: идите тихо, без бега и сонара"


func hint_for(node: Node) -> String:
	match _kind(node):
		"task_keycard":
			return "[E] Взять ключ-карту"
		"task_valve":
			return "Давление сброшено" if done[1] else "Удерживайте [E] — сбросить давление (шумно!)"
		"task_console":
			return "Сигнал зафиксирован" if done[2] else "[E] Подстроить частоту (%d / %d)" % [_console_step, STEPS]
		"task_oxygen":
			return "[E] Подключить аварийный баллон O2"
		"task_panel":
			return "Щит включён" if done[4] else "[E] Переключить рубильник (%d / %d)" % [_switches, STEPS]
		"task_blackbox":
			return "[E] Забрать чёрный ящик"
		"task_generator":
			return "Генератор работает" if done[7] else "[E] Запустить генератор (очень громко!)"
		"task_code":
			return "[E] Взять код доступа"
		"task_exit":
			if _ready_for_exit():
				return "[E] Открыть выходной шлюз"
			return "Шлюз заблокирован: сначала задания 1–9 (%d / 9)" % _done_before_exit()
	return ""


# ---------------- Нажатие [E] ----------------

func interact(target: Node) -> void:
	match _kind(target):
		"task_keycard":
			_pickup(target, 0, "Ключ-карта доступа у вас")
		"task_oxygen":
			player.oxygen = minf(player.oxygen + 50.0, PlayerScript.MAX_OXYGEN)
			_pickup(target, 3, "Аварийный баллон подключён: +50 кислорода")
		"task_blackbox":
			_pickup(target, 5, "Чёрный ящик у вас")
		"task_code":
			_pickup(target, 8, "Код доступа найден")
		"task_console":
			_press_console(target)
		"task_panel":
			_press_panel(target)
		"task_generator":
			_start_generator(target)
		"task_exit":
			if _ready_for_exit():
				_set_screen(target, GREEN)
				_complete(9, "Шлюз открывается!")
				exit_opened.emit()
			else:
				message.emit("Шлюз заблокирован: выполнено %d / 9 заданий" % _done_before_exit(), 3.0)


func _pickup(target: Node, index: int, text: String) -> void:
	Sfx.play(self, "beep", -6.0)
	target.queue_free()
	_complete(index, text)


func _press_console(target: Node) -> void:
	if done[2] or _console_cd > 0.0:
		return
	_console_cd = 0.35
	_console_step += 1
	var colors: Array = [Color(0.6, 0.3, 0.05), Color(0.55, 0.55, 0.05), GREEN]
	_set_screen(target, colors[mini(_console_step, STEPS) - 1])
	Sfx.play(self, "beep", -4.0)
	GameEvents.sound_emitted.emit(player.global_position, 6.0, 0.3)
	if _console_step >= STEPS:
		_complete(2, "Сигнал зафиксирован")
	else:
		message.emit("Частота: шаг %d / %d — сигнал усиливается" % [_console_step, STEPS], 2.0)


func _press_panel(target: Node) -> void:
	if done[4]:
		return
	if _switch_cd > 0.0:
		message.emit("Рубильник ещё не встал на место…", 1.0)
		return
	var levers: Array = target.get_meta("levers")
	var lamps: Array = target.get_meta("lamps")
	var lever: Node3D = levers[_switches]
	var lamp: StandardMaterial3D = lamps[_switches]
	lever.rotation.x = -0.7
	lamp.albedo_color = GREEN
	_switches += 1
	_switch_cd = 0.8
	Sfx.play(self, "click", -2.0)
	GameEvents.sound_emitted.emit(player.global_position, 8.0, 0.35)
	if _switches >= STEPS:
		_complete(4, "Электрощит включён")
	else:
		message.emit("Рубильник %d / %d" % [_switches, STEPS], 1.5)


func _start_generator(target: Node) -> void:
	if done[7]:
		return
	_set_screen(target, GREEN)
	var body: Node3D = target as Node3D
	_generator_pos = body.global_position
	_generator_time = 8.0
	_generator_tick = 1.5
	Sfx.play(self, "rumble", 4.0)
	GameEvents.sound_emitted.emit(_generator_pos, 45.0, 1.0)
	_complete(7, "Генератор запущен! Грохот слышно по всему комплексу")


# ---------------- Каждый кадр ----------------

func _process(delta: float) -> void:
	if player == null or GameEvents.game_over:
		return
	_console_cd = maxf(_console_cd - delta, 0.0)
	_switch_cd = maxf(_switch_cd - delta, 0.0)
	_update_valve(delta)
	_update_sensor()
	if _generator_time > 0.0:
		_generator_time -= delta
		_generator_tick -= delta
		if _generator_tick <= 0.0:
			_generator_tick = 1.5
			GameEvents.sound_emitted.emit(_generator_pos, 25.0, 0.4)


func _update_valve(delta: float) -> void:
	# Задание 2: удерживать [E]; чем дольше держишь, тем громче шипит.
	var hovered: Node = player.hovered
	var holding: bool = player.alive and not done[1] and is_instance_valid(hovered) \
		and _kind(hovered) == "task_valve" and Input.is_action_pressed("interact")
	if not holding:
		_valve_progress = maxf(_valve_progress - delta * 2.0, 0.0)
		return
	_valve_progress += delta
	var wheel: Node3D = hovered.get_meta("wheel")
	wheel.rotation.z += delta * 4.0
	_valve_noise -= delta
	if _valve_noise <= 0.0:
		_valve_noise = 0.5
		var k: float = _valve_progress / VALVE_TIME
		GameEvents.sound_emitted.emit(player.global_position, lerpf(4.0, 16.0, k), lerpf(0.25, 0.55, k))
		Sfx.play(self, "click", -10.0)
	if _valve_progress >= VALVE_TIME:
		_valve_progress = 0.0
		_set_screen(hovered, GREEN)
		Sfx.play(self, "hiss", -4.0)
		_complete(1, "Давление сброшено")


func _update_sensor() -> void:
	# Задание 7: пройти зону от края до края без бега и сонара.
	if done[6]:
		return
	var p: Vector3 = player.global_position
	var r: Rect2 = level.sensor_rect
	var inside: bool = r.has_point(Vector2(p.x, p.z))
	if inside and not _in_sensor:
		_in_sensor = true
		_sensor_failed = false
		_sensor_from_left = p.x < r.get_center().x
		message.emit("Зона акустического датчика: без бега и сонара", 3.0)
	if inside:
		var k: float = clampf((p.x - r.position.x) / r.size.x, 0.0, 1.0)
		_sensor_progress = k if _sensor_from_left else 1.0 - k
	elif _in_sensor:
		_in_sensor = false
		if not _sensor_failed and _sensor_progress > 0.9:
			_complete(6, "Зона датчика пройдена бесшумно")
		_sensor_progress = 0.0


func _on_sound(origin: Vector3, _radius: float, loudness: float) -> void:
	if not _in_sensor or _sensor_failed or done[6] or loudness < 0.5:
		return
	if level.sensor_rect.grow(1.0).has_point(Vector2(origin.x, origin.z)):
		_sensor_failed = true
		message.emit("Датчик засёк шум! Выйдите из зоны и пройдите её заново", 3.0)
		_sensor_alarm.call_deferred(origin)


func _sensor_alarm(origin: Vector3) -> void:
	Sfx.play(self, "beep", 0.0)
	GameEvents.sound_emitted.emit(origin, 20.0, 0.45)


# ---------------- Вспомогательное ----------------

func _complete(index: int, text: String) -> void:
	if done[index]:
		return
	done[index] = true
	message.emit("%s   (задания: %d / %d)" % [text, count_done(), TOTAL], 3.5)


func _ready_for_exit() -> bool:
	return _done_before_exit() >= TOTAL - 1


func _done_before_exit() -> int:
	var n: int = 0
	for i in TOTAL - 1:
		if done[i]:
			n += 1
	return n


func _kind(node: Node) -> String:
	if not is_instance_valid(node):
		return ""
	return str(node.get_meta("item_type", ""))


func _set_screen(target: Node, color: Color) -> void:
	if target.has_meta("screen"):
		var mat: StandardMaterial3D = target.get_meta("screen")
		mat.albedo_color = color
