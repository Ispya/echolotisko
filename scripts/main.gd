extends Node3D
## Главная сцена: уровень, игрок, монстры, задания, интерфейс, скример и конец игры.

const PlayerScript := preload("res://scripts/player.gd")
const MonsterScript := preload("res://scripts/monster.gd")
const LevelScript := preload("res://scripts/level.gd")
const TasksScript := preload("res://scripts/tasks.gd")
const Sfx := preload("res://scripts/sfx.gd")
const SonarShader := preload("res://shaders/sonar.gdshader")

const OXYGEN_BONUS: float = 40.0
const SCREAMER_TIME: float = 1.5
const TEXT_COLOR: Color = Color(0.55, 1.0, 0.9)

var level: LevelScript
var player: PlayerScript
var tasks: TasksScript
var monsters: Array = []

var _oxygen_bar: ProgressBar
var _oxygen_label: Label
var _sonar_label: Label
var _goal_label: Label
var _tasks_header: Label
var _tasks_list: Label
var _hint_label: Label
var _progress_label: Label
var _progress_bar: ProgressBar
var _message_label: Label
var _message_time: float = 0.0
var _dark_overlay: ColorRect
var _flash: ColorRect
var _end_panel: ColorRect
var _end_title: Label
var _end_subtitle: Label
var _screamer_active: bool = false
var _screamer_t: float = 0.0


func _ready() -> void:
	GameEvents.reset()
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = SonarShader

	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	level = LevelScript.new()
	add_child(level)
	level.build(mat)

	player = PlayerScript.new()
	player.sonar_material = mat
	player.position = level.player_start + Vector3(0.0, 0.1, 0.0)
	add_child(player)
	player.interact_requested.connect(_on_interact)

	# Два монстра, у каждого свой маршрут патруля по большой карте.
	for i in level.monster_spawns.size():
		var m: MonsterScript = MonsterScript.new()
		m.astar = level.astar
		m.player = player
		var route: Array = level.monster_routes[i]
		m.waypoints.assign(route)
		m.position = level.monster_spawns[i]
		add_child(m)
		monsters.append(m)

	tasks = TasksScript.new()
	tasks.player = player
	tasks.level = level
	add_child(tasks)
	tasks.message.connect(_show_message)
	tasks.exit_opened.connect(_on_exit_opened)

	_build_hud()
	GameEvents.player_died.connect(_on_player_died)
	_show_message("Темно. Q или ЛКМ — сонар. Но существа его слышат… Выполните 10 заданий.", 7.0)


# ---------------- Игровые события ----------------

func _on_interact(target: Node) -> void:
	if GameEvents.game_over:
		return
	var kind: String = str(target.get_meta("item_type", ""))
	if kind == "oxygen":
		player.oxygen = minf(player.oxygen + OXYGEN_BONUS, PlayerScript.MAX_OXYGEN)
		target.queue_free()
		Sfx.play(self, "beep", -6.0)
		_show_message("+%d кислорода" % int(OXYGEN_BONUS), 2.5)
	else:
		tasks.interact(target)


func _on_exit_opened() -> void:
	GameEvents.game_over = true
	player.alive = false
	level.exit_lamp.albedo_color = Color(0.1, 0.7, 0.3)
	Sfx.play(self, "rumble", 0.0)
	for door in level.doors:
		var tw: Tween = create_tween()
		tw.tween_property(door, "position:y", 9.0, 1.5)
	await get_tree().create_timer(1.6).timeout
	_end_game("ШЛЮЗ ОТКРЫТ — ВЫ СПАСЛИСЬ", "Кислорода осталось: %d" % int(player.oxygen), Color(0.0, 0.12, 0.1, 0.8))


func _on_player_died(reason: String) -> void:
	if GameEvents.game_over:
		return
	if reason == "monster":
		_start_screamer()
	else:
		_end_game("ВЫ ПОГИБЛИ", "Кислород закончился", Color(0.0, 0.0, 0.0, 0.9))


func _start_screamer() -> void:
	# 1) взгляд рывком к монстру, 2) монстр бросается в лицо, 3) крик, тряска, вспышки, 4) экран поражения.
	GameEvents.game_over = true
	player.alive = false
	player.hovered = null
	var m: MonsterScript = _closest_monster()
	player.face_point(m.head_position())
	player.shake = 1.6
	Sfx.play(self, "scream", 4.0)
	_screamer_t = 0.0
	_screamer_active = true
	await get_tree().create_timer(0.12).timeout
	m.lunge(player.get_camera())
	await get_tree().create_timer(SCREAMER_TIME - 0.12).timeout
	_screamer_active = false
	_flash.color = Color(0.0, 0.0, 0.0, 0.0)
	_end_game("ВЫ ПОГИБЛИ", "Существо услышало вас", Color(0.45, 0.0, 0.0, 0.85))


func _closest_monster() -> MonsterScript:
	var best: MonsterScript = monsters[0]
	for item in monsters:
		var m: MonsterScript = item
		if m.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position):
			best = m
	return best


func _end_game(title: String, subtitle: String, color: Color) -> void:
	GameEvents.game_over = true
	player.alive = false
	player.hovered = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_end_title.text = title
	_end_subtitle.text = subtitle
	_end_panel.color = color
	_end_panel.visible = true


# ---------------- Интерфейс ----------------

func _build_hud() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	_dark_overlay = _full_rect(root)

	# Слева сверху: кислород, сонар, текущая цель.
	var box: VBoxContainer = VBoxContainer.new()
	box.position = Vector2(24.0, 20.0)
	box.custom_minimum_size = Vector2(300.0, 0.0)
	root.add_child(box)
	_oxygen_label = _make_label(20)
	box.add_child(_oxygen_label)
	_oxygen_bar = _make_bar(PlayerScript.MAX_OXYGEN, Vector2(300.0, 14.0))
	box.add_child(_oxygen_bar)
	_sonar_label = _make_label(18)
	box.add_child(_sonar_label)
	_goal_label = _make_label(16)
	box.add_child(_goal_label)

	# Справа сверху: список заданий X / 10.
	var tasks_box: VBoxContainer = VBoxContainer.new()
	tasks_box.anchor_left = 1.0
	tasks_box.anchor_right = 1.0
	tasks_box.offset_left = -470.0
	tasks_box.offset_right = -20.0
	tasks_box.offset_top = 20.0
	root.add_child(tasks_box)
	_tasks_header = _make_label(20)
	tasks_box.add_child(_tasks_header)
	_tasks_list = _make_label(14)
	_tasks_list.modulate = Color(1.0, 1.0, 1.0, 0.8)
	tasks_box.add_child(_tasks_list)

	# Центр: прицел, подсказка, шкала прогресса.
	var dot: ColorRect = ColorRect.new()
	dot.color = Color(0.6, 1.0, 0.9, 0.8)
	dot.anchor_left = 0.5
	dot.anchor_right = 0.5
	dot.anchor_top = 0.5
	dot.anchor_bottom = 0.5
	dot.offset_left = -2.0
	dot.offset_right = 2.0
	dot.offset_top = -2.0
	dot.offset_bottom = 2.0
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dot)

	_hint_label = _make_label(20)
	_place_wide(_hint_label, 0.5, 24.0)
	root.add_child(_hint_label)

	_progress_label = _make_label(16)
	_place_wide(_progress_label, 0.5, 60.0)
	root.add_child(_progress_label)
	_progress_bar = _make_bar(1.0, Vector2(280.0, 12.0))
	_progress_bar.anchor_left = 0.5
	_progress_bar.anchor_right = 0.5
	_progress_bar.anchor_top = 0.5
	_progress_bar.anchor_bottom = 0.5
	_progress_bar.offset_left = -140.0
	_progress_bar.offset_right = 140.0
	_progress_bar.offset_top = 92.0
	_progress_bar.offset_bottom = 104.0
	root.add_child(_progress_bar)

	_message_label = _make_label(22)
	_place_wide(_message_label, 0.5, -150.0)
	root.add_child(_message_label)

	# Стробоскоп скримера — поверх всего, кроме экрана конца игры.
	_flash = _full_rect(root)

	_end_panel = ColorRect.new()
	_end_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_panel.visible = false
	root.add_child(_end_panel)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_panel.add_child(center)
	var end_box: VBoxContainer = VBoxContainer.new()
	end_box.add_theme_constant_override("separation", 18)
	center.add_child(end_box)
	_end_title = _make_label(46)
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_box.add_child(_end_title)
	_end_subtitle = _make_label(22)
	_end_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_box.add_child(_end_subtitle)
	var again: Button = Button.new()
	again.text = "Играть снова"
	again.custom_minimum_size = Vector2(220.0, 50.0)
	again.add_theme_font_size_override("font_size", 22)
	again.pressed.connect(_restart)
	end_box.add_child(again)


func _full_rect(parent: Control) -> ColorRect:
	var r: ColorRect = ColorRect.new()
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.color = Color(0.0, 0.0, 0.0, 0.0)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)
	return r


func _make_label(size: int) -> Label:
	var l: Label = Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", TEXT_COLOR)
	l.add_theme_color_override("font_shadow_color", Color.BLACK)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _make_bar(max_value: float, size: Vector2) -> ProgressBar:
	var bar: ProgressBar = ProgressBar.new()
	bar.max_value = max_value
	bar.show_percentage = false
	bar.custom_minimum_size = size
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar


func _place_wide(l: Label, anchor_y: float, offset_y: float) -> void:
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.anchor_left = 0.0
	l.anchor_right = 1.0
	l.anchor_top = anchor_y
	l.anchor_bottom = anchor_y
	l.offset_top = offset_y
	l.offset_bottom = offset_y + 32.0


func _show_message(text: String, seconds: float) -> void:
	_message_label.text = text
	_message_time = seconds


func _restart() -> void:
	get_tree().reload_current_scene()


func _process(delta: float) -> void:
	_oxygen_bar.value = player.oxygen
	_oxygen_label.text = "Кислород: %d" % ceili(player.oxygen)
	if player.sonar_cooldown_left <= 0.0:
		_sonar_label.text = "Сонар: ГОТОВ"
	else:
		_sonar_label.text = "Сонар: перезарядка %.1f с" % player.sonar_cooldown_left
	_goal_label.text = tasks.current_goal()
	_tasks_header.text = "Задания: %d / %d" % [tasks.count_done(), TasksScript.TOTAL]
	_tasks_list.text = tasks.list_text()

	var hint: String = ""
	if is_instance_valid(player.hovered):
		if str(player.hovered.get_meta("item_type", "")) == "oxygen":
			hint = "[E] Взять баллон кислорода (+%d)" % int(OXYGEN_BONUS)
		else:
			hint = tasks.hint_for(player.hovered)
	_hint_label.text = hint

	var pr: float = tasks.progress()
	_progress_bar.visible = pr >= 0.0 and not GameEvents.game_over
	_progress_label.visible = _progress_bar.visible
	if _progress_bar.visible:
		_progress_bar.value = pr
		_progress_label.text = tasks.progress_label()

	_message_time -= delta
	_message_label.visible = _message_time > 0.0

	# Мало кислорода — экран темнеет.
	var low: float = clampf(1.0 - player.oxygen / 25.0, 0.0, 1.0)
	_dark_overlay.color = Color(0.0, 0.0, 0.0, low * 0.75)

	# Скример: красно-белый стробоскоп и непрерывная тряска.
	if _screamer_active:
		_screamer_t += delta
		player.shake = maxf(player.shake, 1.2)
		var fade: float = clampf(1.0 - _screamer_t / SCREAMER_TIME, 0.3, 1.0)
		match int(_screamer_t / 0.05) % 3:
			0:
				_flash.color = Color(0.85, 0.0, 0.0, 0.6 * fade)
			1:
				_flash.color = Color(1.0, 1.0, 1.0, 0.3 * fade)
			_:
				_flash.color = Color(0.0, 0.0, 0.0, 0.0)
