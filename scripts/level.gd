extends Node3D
## Уровень «Затопленный отсек Б-4» (~90×76 м). Всё строится кодом по текстовой карте.
## Монстры ищут путь по сетке AStarGrid2D из этой же карты — NavigationMesh запекать не нужно.

const CELL: float = 2.0
const MAX_H: float = 10.0
const DEFAULT_H: float = 4.0
const SOLID: String = "#DTISCXVFWGE"
const DIRS = [Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(1, 0, 0)]

# Карта: 1 символ = клетка 2×2 м, север сверху.
#  # стена/переборка   . пол   P старт   M, N монстры   1–9 патруль M   a–i патруль N
#  K ключ-карта (1)   V вентиль (2)   F консоль частоты (3)   A аварийный баллон (4)
#  W щит рубильников (5)   B чёрный ящик (6)   z зона датчика (7)   G генератор (8)
#  Q код доступа (9)   E терминал шлюза (10)   O баллон кислорода
#  T резервуар (блок 2×2)   I опора   S стеллаж   C колонна   X платформа 3×3   D дверь шлюза
const MAP = [
	"#########################DDD#################",
	"######################.E.......##############",
	"######################.........##############",
	"######################........O##############",
	"#########################...#################",
	"#########################...#################",
	"#########################.5.#################",
	"#########################...#################",
	"#########################...#################",
	"#################..................B#########",
	"#################.1.M............6..#########",
	"#################.........C.........#########",
	"##Q....#..SSSS..#......C.....C......#########",
	"##.SSS.#......4##...................#########",
	"##.....#.SSS.S.##........XXX........#########",
	"####.###.....S..#.....C..XXX..C.....#########",
	"##...S...2.#.S...........XXX........#########",
	"##.S.S.SSS.#..............F.........#########",
	"##.S...S...####.#......C.....C......#########",
	"##.SSS.S.S......#.........C.........#########",
	"##.....S.S.SS.S.#O...............7..#########",
	"#####.##.S....S.#################.b##########",
	"##O...S..####.S.#################..##########",
	"##.SS.S..3....S.#################..##########",
	"##.S..SSSS.#.SS.#############.a............G#",
	"##.S.A.....#....#############............I..#",
	"##...S.S.S.#.S..#############...TT...TT.....#",
	"####.########################...TT...TT.....#",
	"####.########################..............c#",
	"##...#...####################......I.....I..#",
	"##.K.#...####################.............N.#",
	"####.#...####################...TT...TT.....#",
	"##.......###W################...TT...TT.....#",
	"##.............zzzzzzzzzz..e................#",
	"##..P....####################......I........#",
	"##......O####################..............d#",
	"#############################.O.........V...#",
	"#############################################",
]

# Отсеки: rect = [столбец, строка, ширина, высота] в клетках, height = потолок в метрах.
const ZONES = [
	{"rect": [2, 27, 7, 9], "height": 3.2, "style": "ribs"},      # 1 стартовый шлюз
	{"rect": [9, 32, 20, 2], "height": 2.6, "style": "tunnel"},   # 2 кабельный тоннель
	{"rect": [29, 24, 15, 13], "height": 9.0, "style": "pump"},   # 3 насосный зал
	{"rect": [2, 12, 14, 15], "height": 4.5, "style": "maze"},    # 4 лабиринт стеллажей
	{"rect": [16, 9, 20, 15], "height": 10.0, "style": "atrium"}, # 5 акустический атриум
	{"rect": [21, 0, 11, 9], "height": 6.0, "style": "north"},    # 6 северный тупик
]

var astar: AStarGrid2D
var material: ShaderMaterial
var player_start: Vector3 = Vector3.ZERO
var monster_spawns: Array[Vector3] = []
var monster_routes: Array = []
var doors: Array[Node3D] = []
var exit_lamp: StandardMaterial3D
var sensor_rect: Rect2 = Rect2()

var _rows: int = 0
var _cols: int = 0
var _decor: Node3D


func build(mat: ShaderMaterial) -> void:
	material = mat
	_rows = MAP.size()
	var first: String = MAP[0]
	_cols = first.length()
	_decor = Node3D.new()
	_decor.name = "Decor"
	add_child(_decor)

	astar = AStarGrid2D.new()
	astar.region = Rect2i(0, 0, _cols, _rows)
	astar.cell_size = Vector2(1.0, 1.0)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	astar.update()

	var w: float = _cols * CELL
	var d: float = _rows * CELL
	_static_box(Vector3(w * 0.5, -0.1, d * 0.5), Vector3(w, 0.2, d))

	var spawn_m: Vector3 = Vector3.ZERO
	var spawn_n: Vector3 = Vector3.ZERO
	var route_m: Dictionary = {}
	var route_n: Dictionary = {}
	var sensor_min: int = 9999
	var sensor_max: int = -1
	var sensor_row: int = 0

	for r in _rows:
		_build_wall_row(r)
		_build_ceiling_row(r)
		for c in _cols:
			var ch: String = _ch(c, r)
			if SOLID.contains(ch):
				astar.set_point_solid(Vector2i(c, r), true)
			var pos: Vector3 = _cell_pos(c, r)
			var h: float = height_at(c, r)
			match ch:
				"P":
					player_start = pos
				"M":
					spawn_m = pos
				"N":
					spawn_n = pos
				"O":
					_spawn_oxygen(pos)
				"K":
					var card: BoxMesh = _box(Vector3(0.35, 0.03, 0.22))
					_spawn_pedestal_item(pos, "task_keycard", card, Color(0.6, 0.48, 0.1))
				"Q":
					var tablet: BoxMesh = _box(Vector3(0.3, 0.04, 0.4))
					_spawn_pedestal_item(pos, "task_code", tablet, Color(0.1, 0.55, 0.7))
				"A":
					_spawn_emergency_tank(pos)
				"B":
					_spawn_black_box(pos)
				"V":
					_spawn_valve(c, r, h)
				"F":
					_spawn_console(c, r)
				"W":
					_spawn_panel(c, r)
				"G":
					_spawn_generator(c, r)
				"E":
					_spawn_terminal(c, r)
				"D":
					_spawn_door(pos, h)
				"z":
					sensor_min = mini(sensor_min, c)
					sensor_max = maxi(sensor_max, c)
					sensor_row = r
				"T":
					if _ch(c - 1, r) != "T" and _ch(c, r - 1) != "T":
						_spawn_tank(Vector3((c + 1) * CELL, 0.0, (r + 1) * CELL), h)
				"I":
					_spawn_pillar(pos, h)
				"S":
					_spawn_shelf(pos, c, r)
				"C":
					_spawn_column(pos, h)
				"X":
					if _ch(c - 1, r) == "X" and _ch(c + 1, r) == "X" and _ch(c, r - 1) == "X" and _ch(c, r + 1) == "X":
						_spawn_platform(pos)
				_:
					if ch.is_valid_int():
						route_m[ch.to_int()] = pos
					elif "abcdefghi".contains(ch):
						route_n[ch] = pos

	for zone in ZONES:
		_decorate_zone(zone)

	if sensor_max >= 0:
		sensor_rect = Rect2(sensor_min * CELL, sensor_row * CELL, (sensor_max - sensor_min + 1) * CELL, CELL)
		_decorate_sensor(height_at(sensor_min, sensor_row))

	monster_spawns = [spawn_m, spawn_n]
	monster_routes = [_sorted_route(route_m), _sorted_route(route_n)]


func height_at(c: int, r: int) -> float:
	for zone in ZONES:
		var rc: Array = zone["rect"]
		var c0: int = rc[0]
		var r0: int = rc[1]
		var zw: int = rc[2]
		var zh: int = rc[3]
		if c >= c0 and c < c0 + zw and r >= r0 and r < r0 + zh:
			return float(zone["height"])
	return DEFAULT_H


func glow(color: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m


# ---------------- Каркас: стены, потолки ----------------

func _build_wall_row(r: int) -> void:
	var start: int = -1
	for c in _cols + 1:
		var wall: bool = c < _cols and _ch(c, r) == "#"
		if wall and start < 0:
			start = c
		elif not wall and start >= 0:
			var x0: float = start * CELL
			var x1: float = c * CELL
			_static_box(Vector3((x0 + x1) * 0.5, MAX_H * 0.5, r * CELL + CELL * 0.5), Vector3(x1 - x0, MAX_H, CELL))
			start = -1


func _build_ceiling_row(r: int) -> void:
	# Потолок каждого отсека на своей высоте; над ним — сплошной блок до MAX_H.
	var start: int = -1
	var cur_h: float = 0.0
	for c in _cols + 1:
		var h: float = -1.0
		if c < _cols and _ch(c, r) != "#":
			h = height_at(c, r)
		if start >= 0 and h != cur_h:
			var x0: float = start * CELL
			var x1: float = c * CELL
			var size: Vector3 = Vector3(x1 - x0, MAX_H - cur_h + 0.2, CELL)
			_vis(_decor, _box(size), Vector3((x0 + x1) * 0.5, cur_h + size.y * 0.5, r * CELL + CELL * 0.5))
			start = -1
		if h > 0.0 and start < 0:
			start = c
			cur_h = h


# ---------------- Отделка отсеков ----------------

func _decorate_zone(zone: Dictionary) -> void:
	var rc: Array = zone["rect"]
	var c0: int = rc[0]
	var r0: int = rc[1]
	var zw: int = rc[2]
	var zh: int = rc[3]
	var h: float = zone["height"]
	var style: String = zone["style"]
	if style == "north":
		_decorate_arches(c0, r0, zw, zh, h)
	for r in range(r0, r0 + zh):
		for c in range(c0, c0 + zw):
			if _ch(c, r) == "#":
				continue
			for item in DIRS:
				var dir: Vector3 = item
				if _ch(c + int(dir.x), r + int(dir.z)) != "#":
					continue
				match style:
					"ribs":
						_deco_ribs(c, r, dir, h)
					"tunnel":
						if dir.z != 0.0:
							_deco_tunnel(c, r, dir, h)
					"pump":
						if (c + r) % 2 == 0:
							_deco_wall_pipe(c, r, dir, h)
					"maze":
						_deco_rail(c, r, dir, 2.3)
					"atrium":
						_deco_panels(c, r, dir)
					"north":
						_deco_rail(c, r, dir, 0.6)


func _face(c: int, r: int, dir: Vector3) -> Vector3:
	return _cell_pos(c, r) + dir * (CELL * 0.5)


func _along(dir: Vector3) -> Vector3:
	return Vector3(absf(dir.z), 0.0, absf(dir.x))


func _wall_box(dir: Vector3, along: float, out: float, height: float) -> Vector3:
	var t: Vector3 = _along(dir)
	return Vector3(t.x * along + absf(dir.x) * out, height, t.z * along + absf(dir.z) * out)


func _deco_ribs(c: int, r: int, dir: Vector3, h: float) -> void:
	# Стартовый шлюз: частые вертикальные рёбра жёсткости + два пояса.
	var face: Vector3 = _face(c, r, dir)
	var t: Vector3 = _along(dir)
	for off in [-0.5, 0.5]:
		var o: float = off
		_vis(_decor, _box(_wall_box(dir, 0.22, 0.3, h)), face - dir * 0.15 + t * o + Vector3(0.0, h * 0.5, 0.0))
	for y in [1.1, h - 0.45]:
		var yy: float = y
		_vis(_decor, _box(_wall_box(dir, CELL, 0.12, 0.14)), face - dir * 0.06 + Vector3(0.0, yy, 0.0))


func _deco_tunnel(c: int, r: int, dir: Vector3, h: float) -> void:
	# Кабельный тоннель: трубы у пола, лотки с кабелями под потолком.
	var face: Vector3 = _face(c, r, dir)
	var side: Vector3 = Vector3(0.0, 0.0, PI * 0.5)
	_vis(_decor, _cyl(0.14, 0.14, CELL), face - dir * 0.2 + Vector3(0.0, 0.2, 0.0), side)
	_vis(_decor, _cyl(0.09, 0.09, CELL), face - dir * 0.42 + Vector3(0.0, 0.13, 0.0), side)
	_vis(_decor, _box(Vector3(CELL, 0.05, 0.42)), face - dir * 0.3 + Vector3(0.0, h - 0.34, 0.0))
	_vis(_decor, _cyl(0.04, 0.04, CELL), face - dir * 0.18 + Vector3(0.0, h - 0.29, 0.0), side)
	_vis(_decor, _cyl(0.05, 0.05, CELL), face - dir * 0.38 + Vector3(0.0, h - 0.28, 0.0), side)
	_vis(_decor, _box(Vector3(0.05, 0.3, 0.45)), face - dir * 0.25 + Vector3(0.0, h - 0.17, 0.0))


func _deco_wall_pipe(c: int, r: int, dir: Vector3, h: float) -> void:
	var face: Vector3 = _face(c, r, dir)
	_vis(_decor, _cyl(0.2, 0.2, h), face - dir * 0.25 + _along(dir) * 0.4 + Vector3(0.0, h * 0.5, 0.0))
	_vis(_decor, _box(_wall_box(dir, 0.6, 0.35, 0.1)), face - dir * 0.17 + _along(dir) * 0.4 + Vector3(0.0, 2.5, 0.0))


func _deco_rail(c: int, r: int, dir: Vector3, y: float) -> void:
	var face: Vector3 = _face(c, r, dir)
	_vis(_decor, _box(_wall_box(dir, CELL, 0.16, 0.1)), face - dir * 0.08 + Vector3(0.0, y, 0.0))
	_vis(_decor, _box(_wall_box(dir, 0.1, 0.1, y)), face - dir * 0.05 + Vector3(0.0, y * 0.5, 0.0))


func _deco_panels(c: int, r: int, dir: Vector3) -> void:
	# Атриум: ромбовидные акустические панели в два яруса.
	var face: Vector3 = _face(c, r, dir)
	var rot: Vector3 = Vector3(0.0, 0.0, PI * 0.25) if dir.z != 0.0 else Vector3(PI * 0.25, 0.0, 0.0)
	for y in [3.0, 6.0]:
		var yy: float = y
		_vis(_decor, _box(_wall_box(dir, 0.95, 0.14, 0.95)), face - dir * 0.08 + Vector3(0.0, yy, 0.0), rot)


func _decorate_arches(c0: int, r0: int, zw: int, zh: int, h: float) -> void:
	# Северный тупик: массивные П-образные арки через каждые 4 м.
	for r in range(r0, r0 + zh):
		if r % 2 == 0:
			continue
		var start: int = -1
		for c in range(c0, c0 + zw + 1):
			var open: bool = c < c0 + zw and _ch(c, r) != "#"
			if open and start < 0:
				start = c
			elif not open and start >= 0:
				var x0: float = start * CELL
				var x1: float = c * CELL
				var z: float = r * CELL + CELL * 0.5
				_vis(_decor, _box(Vector3(0.45, h, 0.6)), Vector3(x0 + 0.22, h * 0.5, z))
				_vis(_decor, _box(Vector3(0.45, h, 0.6)), Vector3(x1 - 0.22, h * 0.5, z))
				_vis(_decor, _box(Vector3(x1 - x0, 0.5, 0.6)), Vector3((x0 + x1) * 0.5, h - 0.25, z))
				_vis(_decor, _box(Vector3(1.2, 0.25, 0.4)), Vector3(x0 + 0.6, h - 0.75, z), Vector3(0.0, 0.0, -PI * 0.25))
				_vis(_decor, _box(Vector3(1.2, 0.25, 0.4)), Vector3(x1 - 0.6, h - 0.75, z), Vector3(0.0, 0.0, PI * 0.25))
				start = -1


func _decorate_sensor(h: float) -> void:
	# Зона акустического датчика: жёлтые полосы на полу по краям, красные датчики на потолке.
	var stripe: StandardMaterial3D = glow(Color(0.6, 0.5, 0.05))
	var sensor: StandardMaterial3D = glow(Color(0.55, 0.04, 0.04))
	var zc: float = sensor_rect.position.y + CELL * 0.5
	var x0: float = sensor_rect.position.x
	var x1: float = sensor_rect.end.x
	_vis(_decor, _box(Vector3(0.25, 0.03, CELL)), Vector3(x0, 0.02, zc), Vector3.ZERO, stripe)
	_vis(_decor, _box(Vector3(0.25, 0.03, CELL)), Vector3(x1, 0.02, zc), Vector3.ZERO, stripe)
	var x: float = x0 + 1.0
	while x < x1:
		_vis(_decor, _box(Vector3(0.18, 0.08, 0.18)), Vector3(x, h - 0.05, zc), Vector3.ZERO, sensor)
		_vis(_decor, _box(Vector3(0.5, 0.02, 0.08)), Vector3(x, 0.015, zc), Vector3.ZERO, stripe)
		x += 2.0


# ---------------- Крупные объекты отсеков ----------------

func _spawn_tank(center: Vector3, h: float) -> void:
	var body: StaticBody3D = _body(center)
	var tank_h: float = h - 1.6
	_col_cyl(body, 1.75, tank_h, Vector3(0.0, tank_h * 0.5, 0.0))
	_vis(body, _cyl(1.75, 1.75, tank_h), Vector3(0.0, tank_h * 0.5, 0.0))
	for y in [1.2, tank_h * 0.5, tank_h - 1.0]:
		var yy: float = y
		_vis(body, _cyl(1.9, 1.9, 0.22), Vector3(0.0, yy, 0.0))
	_vis(body, _cyl(0.9, 1.6, 0.6), Vector3(0.0, tank_h + 0.3, 0.0))
	_vis(body, _cyl(0.28, 0.28, h - tank_h), Vector3(0.0, tank_h + (h - tank_h) * 0.5, 0.0))
	_vis(body, _cyl(0.2, 0.2, 2.4), Vector3(1.6, 1.5, 0.0), Vector3(0.0, 0.0, PI * 0.5))


func _spawn_pillar(pos: Vector3, h: float) -> void:
	var body: StaticBody3D = _body(pos)
	_col_box(body, Vector3(0.9, h, 0.9), Vector3(0.0, h * 0.5, 0.0))
	_vis(body, _box(Vector3(0.9, h, 0.9)), Vector3(0.0, h * 0.5, 0.0))
	_vis(body, _box(Vector3(1.4, 0.4, 1.4)), Vector3(0.0, 0.2, 0.0))
	_vis(body, _box(Vector3(1.4, 0.4, 1.4)), Vector3(0.0, h - 0.2, 0.0))


func _spawn_shelf(pos: Vector3, c: int, r: int) -> void:
	# Стеллаж во всю клетку: стойки, полки и случайные ящики.
	var body: StaticBody3D = _body(pos)
	_col_box(body, Vector3(1.8, 2.8, 1.8), Vector3(0.0, 1.4, 0.0))
	for sx in [-0.85, 0.85]:
		for sz in [-0.85, 0.85]:
			var px: float = sx
			var pz: float = sz
			_vis(body, _box(Vector3(0.08, 2.8, 0.08)), Vector3(px, 1.4, pz))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = c * 1000 + r
	for y in [0.25, 0.95, 1.65, 2.35]:
		var yy: float = y
		_vis(body, _box(Vector3(1.8, 0.05, 1.8)), Vector3(0.0, yy, 0.0))
		if rng.randf() < 0.7:
			var s: Vector3 = Vector3(rng.randf_range(0.4, 0.9), rng.randf_range(0.25, 0.55), rng.randf_range(0.4, 0.9))
			_vis(body, _box(s), Vector3(rng.randf_range(-0.4, 0.4), yy + s.y * 0.5 + 0.03, rng.randf_range(-0.4, 0.4)))


func _spawn_column(pos: Vector3, h: float) -> void:
	var body: StaticBody3D = _body(pos)
	_col_cyl(body, 0.6, h, Vector3(0.0, h * 0.5, 0.0))
	_vis(body, _cyl(0.6, 0.6, h), Vector3(0.0, h * 0.5, 0.0))
	_vis(body, _cyl(0.9, 0.9, 0.4), Vector3(0.0, 0.2, 0.0))
	_vis(body, _cyl(0.9, 0.9, 0.4), Vector3(0.0, h - 0.2, 0.0))
	_vis(body, _cyl(0.75, 0.75, 0.15), Vector3(0.0, h * 0.5, 0.0))


func _spawn_platform(pos: Vector3) -> void:
	# Центральная платформа атриума: ступенчатый диск, мачта и кольца.
	var body: StaticBody3D = _body(pos)
	_col_cyl(body, 2.8, 0.8, Vector3(0.0, 0.4, 0.0))
	_vis(body, _cyl(3.1, 3.1, 0.25), Vector3(0.0, 0.125, 0.0))
	_vis(body, _cyl(2.8, 2.8, 0.8), Vector3(0.0, 0.4, 0.0))
	_vis(body, _cyl(0.25, 0.35, 6.0), Vector3(0.0, 3.8, 0.0))
	var rail: TorusMesh = TorusMesh.new()
	rail.inner_radius = 2.55
	rail.outer_radius = 2.65
	_vis(body, rail, Vector3(0.0, 1.7, 0.0))
	var ring: TorusMesh = TorusMesh.new()
	ring.inner_radius = 1.2
	ring.outer_radius = 1.35
	_vis(body, ring, Vector3(0.0, 6.8, 0.0))
	for i in 6:
		var a: float = TAU * float(i) / 6.0
		_vis(body, _box(Vector3(0.06, 0.9, 0.06)), Vector3(cos(a) * 2.6, 1.25, sin(a) * 2.6))


func _spawn_door(pos: Vector3, h: float) -> void:
	var door: StaticBody3D = _static_box(pos + Vector3(0.0, h * 0.5, 0.0), Vector3(CELL, h, CELL))
	doors.append(door)
	if exit_lamp == null:
		exit_lamp = glow(Color(0.6, 0.05, 0.03))
		_vis(_decor, _box(Vector3(5.6, 0.12, 0.1)), pos + Vector3(CELL, h - 0.4, CELL * 0.5 + 0.06), Vector3.ZERO, exit_lamp)


# ---------------- Предметы и задания ----------------

func _spawn_oxygen(pos: Vector3) -> void:
	var body: StaticBody3D = _body(pos)
	body.set_meta("item_type", "oxygen")
	_col_box(body, Vector3(0.5, 0.9, 0.5), Vector3(0.0, 0.45, 0.0))
	_vis(body, _cyl(0.2, 0.2, 0.9), Vector3(0.0, 0.45, 0.0), Vector3.ZERO, glow(Color(0.1, 0.3, 0.6)))


func _spawn_pedestal_item(pos: Vector3, kind: String, mesh: Mesh, color: Color) -> void:
	var body: StaticBody3D = _body(pos)
	body.set_meta("item_type", kind)
	_col_box(body, Vector3(0.6, 0.9, 0.6), Vector3(0.0, 0.45, 0.0))
	_vis(body, _box(Vector3(0.6, 0.9, 0.6)), Vector3(0.0, 0.45, 0.0))
	_vis(body, mesh, Vector3(0.0, 0.93, 0.0), Vector3.ZERO, glow(color))


func _spawn_emergency_tank(pos: Vector3) -> void:
	var body: StaticBody3D = _body(pos)
	body.set_meta("item_type", "task_oxygen")
	_col_box(body, Vector3(0.6, 1.2, 0.6), Vector3(0.0, 0.6, 0.0))
	_vis(body, _cyl(0.26, 0.26, 1.1), Vector3(0.0, 0.55, 0.0), Vector3.ZERO, glow(Color(0.6, 0.22, 0.04)))
	_vis(body, _cyl(0.27, 0.27, 0.1), Vector3(0.0, 0.8, 0.0), Vector3.ZERO, glow(Color(0.6, 0.6, 0.6)))
	_vis(body, _cyl(0.06, 0.08, 0.2), Vector3(0.0, 1.2, 0.0), Vector3.ZERO, glow(Color(0.6, 0.6, 0.6)))


func _spawn_black_box(pos: Vector3) -> void:
	var body: StaticBody3D = _body(pos)
	body.set_meta("item_type", "task_blackbox")
	_col_box(body, Vector3(0.6, 0.5, 0.5), Vector3(0.0, 0.25, 0.0))
	_vis(body, _box(Vector3(0.55, 0.38, 0.42)), Vector3(0.0, 0.19, 0.0), Vector3.ZERO, glow(Color(0.7, 0.33, 0.03)))
	_vis(body, _box(Vector3(0.3, 0.06, 0.06)), Vector3(0.0, 0.42, 0.0), Vector3.ZERO, glow(Color(0.5, 0.5, 0.5)))


func _spawn_valve(c: int, r: int, h: float) -> void:
	var body: StaticBody3D = _object_body(c, r, 0.6)
	body.set_meta("item_type", "task_valve")
	_col_box(body, Vector3(0.8, 1.8, 1.0), Vector3(0.0, 0.9, 0.0))
	_vis(body, _cyl(0.2, 0.2, h), Vector3(0.0, h * 0.5, -0.1))
	_vis(body, _cyl(0.12, 0.12, 0.5), Vector3(0.0, 1.3, 0.2), Vector3(PI * 0.5, 0.0, 0.0))
	var pivot: Node3D = Node3D.new()
	pivot.position = Vector3(0.0, 1.3, 0.47)
	body.add_child(pivot)
	var wheel_mat: StandardMaterial3D = glow(Color(0.55, 0.08, 0.05))
	var wheel: TorusMesh = TorusMesh.new()
	wheel.inner_radius = 0.28
	wheel.outer_radius = 0.36
	_vis(pivot, wheel, Vector3.ZERO, Vector3(PI * 0.5, 0.0, 0.0), wheel_mat)
	_vis(pivot, _box(Vector3(0.6, 0.05, 0.05)), Vector3.ZERO, Vector3.ZERO, wheel_mat)
	_vis(pivot, _box(Vector3(0.05, 0.6, 0.05)), Vector3.ZERO, Vector3.ZERO, wheel_mat)
	body.set_meta("wheel", pivot)
	body.set_meta("screen", wheel_mat)


func _spawn_console(c: int, r: int) -> void:
	var body: StaticBody3D = _object_body(c, r, 0.0)
	body.set_meta("item_type", "task_console")
	_col_box(body, Vector3(1.4, 1.3, 0.8), Vector3(0.0, 0.65, 0.0))
	_vis(body, _box(Vector3(1.4, 0.9, 0.7)), Vector3(0.0, 0.45, 0.0))
	var screen: StandardMaterial3D = glow(Color(0.5, 0.08, 0.05))
	_vis(body, _box(Vector3(1.2, 0.5, 0.04)), Vector3(0.0, 1.15, -0.1), Vector3(-0.5, 0.0, 0.0), screen)
	for i in 3:
		_vis(body, _cyl(0.06, 0.06, 0.08), Vector3(-0.4 + 0.4 * i, 0.93, 0.2))
	body.set_meta("screen", screen)


func _spawn_panel(c: int, r: int) -> void:
	var body: StaticBody3D = _object_body(c, r, 0.75)
	body.set_meta("item_type", "task_panel")
	_col_box(body, Vector3(1.3, 2.0, 0.5), Vector3(0.0, 1.0, 0.0))
	_vis(body, _box(Vector3(1.3, 1.6, 0.4)), Vector3(0.0, 1.2, 0.0))
	var levers: Array = []
	var lamps: Array = []
	for i in 3:
		var pivot: Node3D = Node3D.new()
		pivot.position = Vector3(-0.4 + 0.4 * i, 1.1, 0.24)
		pivot.rotation.x = 0.7
		body.add_child(pivot)
		_vis(pivot, _box(Vector3(0.07, 0.4, 0.07)), Vector3(0.0, 0.2, 0.0))
		var lamp: StandardMaterial3D = glow(Color(0.5, 0.06, 0.04))
		_vis(body, _box(Vector3(0.12, 0.08, 0.04)), Vector3(-0.4 + 0.4 * i, 1.75, 0.21), Vector3.ZERO, lamp)
		levers.append(pivot)
		lamps.append(lamp)
	body.set_meta("levers", levers)
	body.set_meta("lamps", lamps)


func _spawn_generator(c: int, r: int) -> void:
	var body: StaticBody3D = _object_body(c, r, 0.35)
	body.set_meta("item_type", "task_generator")
	_col_box(body, Vector3(1.8, 1.6, 1.2), Vector3(0.0, 0.8, 0.0))
	_vis(body, _box(Vector3(1.8, 0.3, 1.2)), Vector3(0.0, 0.15, 0.0))
	_vis(body, _box(Vector3(1.4, 1.1, 0.9)), Vector3(0.0, 0.85, 0.0))
	_vis(body, _cyl(0.15, 0.15, 1.6), Vector3(0.5, 2.0, -0.3))
	for i in 4:
		_vis(body, _box(Vector3(0.04, 0.8, 0.92)), Vector3(-0.5 + 0.2 * i, 0.85, 0.0))
	var lamp: StandardMaterial3D = glow(Color(0.5, 0.06, 0.04))
	_vis(body, _box(Vector3(0.2, 0.2, 0.2)), Vector3(-0.5, 1.5, 0.2), Vector3.ZERO, lamp)
	body.set_meta("screen", lamp)


func _spawn_terminal(c: int, r: int) -> void:
	var body: StaticBody3D = _object_body(c, r, 0.5)
	body.set_meta("item_type", "task_exit")
	_col_box(body, Vector3(0.9, 1.5, 0.6), Vector3(0.0, 0.75, 0.0))
	_vis(body, _box(Vector3(0.9, 1.5, 0.5)), Vector3(0.0, 0.75, 0.0))
	var screen: StandardMaterial3D = glow(Color(0.5, 0.08, 0.05))
	_vis(body, _box(Vector3(0.6, 0.4, 0.02)), Vector3(0.0, 1.15, 0.26), Vector3.ZERO, screen)
	body.set_meta("screen", screen)


# ---------------- Вспомогательное ----------------

func _ch(c: int, r: int) -> String:
	if r < 0 or r >= _rows or c < 0 or c >= _cols:
		return "#"
	var line: String = MAP[r]
	return line[c]


func _cell_pos(c: int, r: int) -> Vector3:
	return Vector3(c * CELL + CELL * 0.5, 0.0, r * CELL + CELL * 0.5)


func _wall_dir(c: int, r: int) -> Vector3:
	for item in DIRS:
		var dir: Vector3 = item
		if _ch(c + int(dir.x), r + int(dir.z)) == "#":
			return dir
	return Vector3.ZERO


func _object_body(c: int, r: int, offset: float) -> StaticBody3D:
	# Объект прижат к стене, лицевая сторона (локальная +Z) смотрит в комнату.
	var wall: Vector3 = _wall_dir(c, r)
	var out: Vector3 = -wall if wall != Vector3.ZERO else Vector3(0.0, 0.0, 1.0)
	var body: StaticBody3D = _body(_cell_pos(c, r) + wall * offset)
	body.rotation.y = atan2(out.x, out.z)
	return body


func _sorted_route(route: Dictionary) -> Array[Vector3]:
	var keys: Array = route.keys()
	keys.sort()
	var result: Array[Vector3] = []
	for key in keys:
		var p: Vector3 = route[key]
		result.append(p)
	return result


func _body(pos: Vector3) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.position = pos
	add_child(body)
	return body


func _static_box(center: Vector3, size: Vector3) -> StaticBody3D:
	var body: StaticBody3D = _body(center)
	_vis(body, _box(size), Vector3.ZERO)
	_col_box(body, size, Vector3.ZERO)
	return body


func _col_box(body: Node3D, size: Vector3, pos: Vector3) -> void:
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	var col: CollisionShape3D = CollisionShape3D.new()
	col.shape = shape
	col.position = pos
	body.add_child(col)


func _col_cyl(body: Node3D, radius: float, height: float, pos: Vector3) -> void:
	var shape: CylinderShape3D = CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	var col: CollisionShape3D = CollisionShape3D.new()
	col.shape = shape
	col.position = pos
	body.add_child(col)


func _vis(parent: Node, mesh: Mesh, pos: Vector3, rot: Vector3 = Vector3.ZERO, mat: Material = null) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat if mat != null else material
	parent.add_child(mi)
	return mi


func _box(size: Vector3) -> BoxMesh:
	var m: BoxMesh = BoxMesh.new()
	m.size = size
	return m


func _cyl(top: float, bottom: float, height: float) -> CylinderMesh:
	var m: CylinderMesh = CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = 16
	m.rings = 1
	return m
