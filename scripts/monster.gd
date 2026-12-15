extends CharacterBody3D
## Слепой монстр: патруль → проверка звука → погоня → выпад (скример). Не видит, только слышит.
## Путь ищет по сетке AStarGrid2D уровня (astar передаёт main.gd).

enum State { PATROL, INVESTIGATE, CHASE, ATTACK }

const PATROL_SPEED: float = 1.3
const INVESTIGATE_SPEED: float = 2.2
const CHASE_SPEED: float = 3.4
const CHASE_TIME: float = 5.0
const LOOK_TIME: float = 3.0
const CLOSE_HEARING: float = 7.0
const FEEL_DISTANCE: float = 2.5
const KILL_DISTANCE: float = 1.3
const CELL: float = 2.0

var astar: AStarGrid2D
var player: Node3D
var waypoints: Array[Vector3] = []
var state: State = State.PATROL

var _path: Array[Vector3] = []
var _wp_index: int = 0
var _look_timer: float = 0.0
var _chase_timer: float = 0.0
var _repath_timer: float = 0.0
var _reveal: float = 0.0
var _last_pulse: int = -1

# Внешний вид и анимация
var _mat_body: StandardMaterial3D
var _mat_accent: StandardMaterial3D
var _rig: Node3D
var _torso: Node3D
var _head: Node3D
var _jaw: Node3D
var _limbs: Array = []
var _time: float = 0.0
var _walk_phase: float = 0.0
var _twitch_timer: float = 0.0
var _head_target: Vector3 = Vector3.ZERO
var _torso_twitch: float = 0.0

# Рваное ускорение
var _burst_timer: float = 0.0
var _burst_mul: float = 1.0
var _burst_on: bool = false

# Выпад-скример
var _lunge_cam: Camera3D
var _lunge_t: float = 0.0


func _ready() -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	collision_layer = 2
	collision_mask = 1

	var shape: CapsuleShape3D = CapsuleShape3D.new()
	shape.radius = 0.4
	shape.height = 2.2
	var col: CollisionShape3D = CollisionShape3D.new()
	col.shape = shape
	col.position.y = 1.1
	add_child(col)

	# Без сонара — чёрный силуэт; волна делает его кроваво-красным.
	_mat_body = _unshaded()
	_mat_accent = _unshaded()
	_build_body()

	GameEvents.sound_emitted.connect(_on_sound)
	if not waypoints.is_empty():
		_set_destination(waypoints[0])


# ---------------- Поведение ----------------

func _physics_process(delta: float) -> void:
	if GameEvents.game_over or state == State.ATTACK:
		return

	var speed: float = PATROL_SPEED
	match state:
		State.PATROL:
			if _path.is_empty() and not waypoints.is_empty():
				_wp_index = (_wp_index + 1) % waypoints.size()
				_set_destination(waypoints[_wp_index])
		State.INVESTIGATE:
			speed = INVESTIGATE_SPEED
			if _path.is_empty():
				# Дошёл до звука — замирает и дёргано прислушивается.
				_look_timer -= delta
				rotation.y += delta * 1.2
				if _look_timer <= 0.0:
					state = State.PATROL
		State.CHASE:
			speed = CHASE_SPEED
			_chase_timer -= delta
			_repath_timer -= delta
			if _repath_timer <= 0.0:
				_repath_timer = 0.4
				_set_destination(player.global_position)
			if _chase_timer <= 0.0:
				state = State.INVESTIGATE
				_look_timer = LOOK_TIME

	_follow_path(speed * _speed_multiplier(delta), delta)

	var dist: float = _flat_distance(player.global_position)
	if dist < KILL_DISTANCE:
		GameEvents.player_died.emit("monster")
	elif dist < FEEL_DISTANCE and state != State.CHASE:
		_start_chase()


func _on_sound(origin: Vector3, radius: float, loudness: float) -> void:
	if GameEvents.game_over or state == State.ATTACK:
		return
	var d: float = _flat_distance(origin)
	if d > radius:
		return
	_twitch_timer = 0.0  # услышал — голова сразу дёргается
	if d < CLOSE_HEARING and loudness >= 0.5:
		_start_chase()
	elif state != State.CHASE:
		state = State.INVESTIGATE
		_look_timer = LOOK_TIME
		_set_destination(origin)


func _start_chase() -> void:
	state = State.CHASE
	_chase_timer = CHASE_TIME
	_repath_timer = 0.0


## Вызывается из main.gd при поимке игрока: монстр бросается в лицо камере.
func lunge(cam: Camera3D) -> void:
	state = State.ATTACK
	_lunge_cam = cam
	_lunge_t = 0.0
	_reveal = 99.0
	_twitch_timer = 0.0


func head_position() -> Vector3:
	return _head.global_position


func _speed_multiplier(delta: float) -> float:
	# Не плавный шаг, а рывки: короткий бросок — резкая остановка.
	_burst_timer -= delta
	if _burst_timer <= 0.0:
		if state == State.PATROL:
			if randf() < 0.25:
				_burst_mul = 0.0
				_burst_timer = randf_range(0.4, 1.0)
				_twitch_timer = 0.0
			else:
				_burst_mul = 1.0
				_burst_timer = randf_range(1.0, 2.5)
		else:
			_burst_on = not _burst_on
			if _burst_on:
				_burst_mul = 1.75
				_burst_timer = randf_range(0.25, 0.5)
			else:
				_burst_mul = 0.3
				_burst_timer = randf_range(0.12, 0.3)
	return _burst_mul


func _set_destination(target: Vector3) -> void:
	_path.clear()
	var from: Vector2i = _to_cell(global_position)
	var to: Vector2i = _to_cell(target)
	if not astar.is_in_boundsv(from) or not astar.is_in_boundsv(to):
		return
	if astar.is_point_solid(from) or astar.is_point_solid(to):
		return
	var cells: Array[Vector2i] = astar.get_id_path(from, to)
	for i in range(1, cells.size()):
		var c: Vector2i = cells[i]
		_path.append(Vector3(c.x * CELL + CELL * 0.5, 0.0, c.y * CELL + CELL * 0.5))
	_path.append(Vector3(target.x, 0.0, target.z))


func _follow_path(speed: float, delta: float) -> void:
	velocity = Vector3.ZERO
	if not _path.is_empty():
		var to: Vector3 = _path[0] - global_position
		to.y = 0.0
		if to.length() < 0.35:
			_path.remove_at(0)
		else:
			var dir: Vector3 = to.normalized()
			velocity = dir * speed
			rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), clampf(8.0 * delta, 0.0, 1.0))
	move_and_slide()
	global_position.y = 0.0


func _flat_distance(p: Vector3) -> float:
	return Vector2(global_position.x - p.x, global_position.z - p.z).length()


func _to_cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))


# ---------------- Анимация ----------------

func _process(delta: float) -> void:
	_time += delta
	_update_reveal(delta)
	_animate(delta)
	if state == State.ATTACK and _lunge_cam != null:
		_update_lunge(delta)


func _update_reveal(delta: float) -> void:
	if GameEvents.sonar_active and GameEvents.sonar_pulse_id != _last_pulse:
		if global_position.distance_to(GameEvents.sonar_origin) <= GameEvents.sonar_radius:
			_last_pulse = GameEvents.sonar_pulse_id
			_reveal = 2.2
	_reveal = maxf(_reveal - delta, 0.0)
	var k: float = minf(_reveal, 1.0) * (0.82 + 0.18 * sin(_time * 37.0))
	_mat_body.albedo_color = Color(0.5, 0.0, 0.015) * k
	_mat_accent.albedo_color = Color(1.0, 0.1, 0.05) * k


func _animate(delta: float) -> void:
	var speed: float = Vector2(velocity.x, velocity.z).length()
	var walk: float = clampf(speed / 2.0, 0.0, 1.0)
	_walk_phase += delta * (1.5 + speed * 2.8)

	# Резкие рывки: новая случайная поза — мгновенный щелчок — неподвижность.
	_twitch_timer -= delta
	if _twitch_timer <= 0.0:
		var amp: float = 0.35
		match state:
			State.PATROL:
				_twitch_timer = randf_range(0.5, 1.4)
				amp = 0.35
			State.INVESTIGATE:
				_twitch_timer = randf_range(0.07, 0.3)
				amp = 1.0
			State.CHASE:
				_twitch_timer = randf_range(0.05, 0.18)
				amp = 0.8
			State.ATTACK:
				_twitch_timer = randf_range(0.03, 0.08)
				amp = 0.5
		_head_target = Vector3(randf_range(-0.6, 0.6), randf_range(-0.9, 0.9), randf_range(-0.7, 0.7)) * amp
		_torso_twitch = randf_range(-0.15, 0.15) * amp
		for limb in _limbs:
			var twitch: Array = limb["twitch"]
			for i in twitch.size():
				twitch[i] = Vector3(randf_range(-0.5, 0.5), randf_range(-0.3, 0.3), randf_range(-0.5, 0.5)) * amp

	var snap: float = clampf(35.0 * delta, 0.0, 1.0)
	_head.rotation = _head.rotation.lerp(_head_target, snap)
	var hunch: float = -0.7 if state == State.CHASE or state == State.ATTACK else -0.35
	_torso.rotation = _torso.rotation.lerp(Vector3(hunch, 0.0, _torso_twitch), clampf(12.0 * delta, 0.0, 1.0))

	var jaw_open: float = 0.05
	match state:
		State.INVESTIGATE:
			jaw_open = 0.15 + randf() * 0.1
		State.CHASE:
			jaw_open = 0.4 + randf() * 0.25
		State.ATTACK:
			jaw_open = 0.85 + randf() * 0.15
	_jaw.rotation.x = lerpf(_jaw.rotation.x, -jaw_open, snap)

	var reach: float = 1.1 if state == State.CHASE or state == State.ATTACK else 0.0
	for limb in _limbs:
		var joints: Array = limb["joints"]
		var rest: Array = limb["rest"]
		var twitch: Array = limb["twitch"]
		var kind: String = limb["kind"]
		var side: float = limb["side"]
		for i in joints.size():
			var joint: Node3D = joints[i]
			var target: Vector3 = rest[i]
			target += twitch[i]
			match kind:
				"leg":
					var ph: float = _walk_phase + (0.0 if side > 0.0 else PI)
					if i == 0:
						target.x += sin(ph) * 0.55 * walk
					else:
						target.x -= maxf(0.0, -cos(ph)) * 0.7 * walk
				"arm":
					if i == 0:
						target.x += reach + sin(_walk_phase + (PI if side > 0.0 else 0.0)) * 0.35 * walk
					else:
						target.x += reach * 0.3
				"tentacle":
					target.x += sin(_time * 2.3 + i * 0.9 + side) * 0.35
					target.z += cos(_time * 1.7 + i * 1.3) * 0.3
			joint.rotation = joint.rotation.lerp(target, clampf(25.0 * delta, 0.0, 1.0))


func _update_lunge(delta: float) -> void:
	# Бросок вплотную к камере: рывком приближается, растёт и трясётся.
	_lunge_t += delta
	var k: float = clampf(_lunge_t / 0.2, 0.0, 1.0)
	var ease_k: float = 1.0 - pow(1.0 - k, 3.0)
	var cam_pos: Vector3 = _lunge_cam.global_position
	var fwd: Vector3 = -_lunge_cam.global_transform.basis.z
	var dist: float = lerpf(2.4, 0.5, ease_k)
	var shake: float = 0.07 if k >= 1.0 else 0.02
	var jitter: Vector3 = Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * shake
	var s: float = lerpf(1.0, 1.3, ease_k) * (1.0 + sin(_lunge_t * 60.0) * 0.05)
	_rig.scale = Vector3.ONE * s
	var flat: Vector3 = cam_pos - global_position
	flat.y = 0.0
	if flat.length() > 0.01:
		rotation.y = atan2(-flat.x, -flat.z)
	global_position += (cam_pos + fwd * dist + jitter) - _head.global_position


# ---------------- Сборка силуэта ----------------

func _build_body() -> void:
	_rig = Node3D.new()
	add_child(_rig)

	# Вытянутое узкое тело с рёберными сегментами, сгорблено вперёд.
	_torso = Node3D.new()
	_torso.position = Vector3(0.0, 1.05, 0.0)
	_torso.rotation.x = -0.35
	_rig.add_child(_torso)
	_part(_torso, _cyl(0.05, 0.06, 1.5), Vector3(0.0, 0.75, 0.0), Vector3.ZERO, _mat_body)
	_part(_torso, _box(Vector3(0.3, 0.12, 0.2)), Vector3(0.0, 0.0, 0.0), Vector3.ZERO, _mat_body)
	for i in 7:
		var y: float = 0.15 + i * 0.2
		var w: float = 0.36 - i * 0.02
		_part(_torso, _box(Vector3(0.16, 0.09, 0.14)), Vector3(0.0, y, 0.05), Vector3.ZERO, _mat_body)
		for s in [-1.0, 1.0]:
			var sd: float = s
			_part(_torso, _box(Vector3(w, 0.035, 0.035)), Vector3(sd * 0.16, y, -0.03), Vector3(0.0, sd * 0.55, sd * 0.25), _mat_accent)
	_part(_torso, _box(Vector3(0.6, 0.08, 0.1)), Vector3(0.0, 1.45, 0.0), Vector3(0.0, 0.0, 0.12), _mat_body)

	# Шея и асимметричная голова с шипами и челюстью.
	var neck: Node3D = Node3D.new()
	neck.position = Vector3(0.0, 1.5, -0.05)
	_torso.add_child(neck)
	_part(neck, _cyl(0.04, 0.05, 0.3), Vector3(0.0, 0.15, -0.05), Vector3(-0.4, 0.0, 0.0), _mat_body)
	_head = Node3D.new()
	_head.position = Vector3(0.0, 0.3, -0.12)
	neck.add_child(_head)
	_part(_head, _box(Vector3(0.24, 0.22, 0.5)), Vector3(0.03, 0.0, -0.1), Vector3(0.1, 0.15, 0.2), _mat_body)
	_part(_head, _sphere(0.14), Vector3(0.12, 0.07, 0.05), Vector3.ZERO, _mat_body)
	_part(_head, _sphere(0.08), Vector3(-0.1, -0.02, -0.3), Vector3.ZERO, _mat_body)
	var spikes: Array = [
		[Vector3(0.05, 0.12, 0.0), Vector3(-0.6, 0.0, 0.3), 0.35],
		[Vector3(-0.08, 0.1, 0.05), Vector3(-0.9, 0.0, -0.5), 0.25],
		[Vector3(0.14, 0.0, -0.25), Vector3(-1.6, 0.0, 1.0), 0.3],
		[Vector3(0.0, 0.08, 0.15), Vector3(0.6, 0.0, 0.2), 0.42],
		[Vector3(-0.12, -0.05, -0.2), Vector3(-1.2, 0.0, -1.3), 0.2],
		[Vector3(0.18, 0.12, 0.1), Vector3(0.2, 0.0, -1.1), 0.28],
	]
	for sp in spikes:
		var length: float = sp[2]
		_part(_head, _cyl(0.0, 0.035, length), sp[0], sp[1], _mat_accent)
	for i in 5:
		_part(_head, _cyl(0.0, 0.015, 0.07), Vector3(-0.06 + i * 0.03, -0.13, -0.3 + i * 0.02), Vector3(PI, 0.0, 0.0), _mat_accent)
	_jaw = Node3D.new()
	_jaw.position = Vector3(0.0, -0.1, 0.1)
	_head.add_child(_jaw)
	_part(_jaw, _box(Vector3(0.2, 0.06, 0.42)), Vector3(0.0, 0.0, -0.2), Vector3.ZERO, _mat_body)
	for i in 5:
		_part(_jaw, _cyl(0.0, 0.016, 0.08), Vector3(-0.07 + i * 0.035, 0.05, -0.05 - i * 0.07), Vector3.ZERO, _mat_accent)

	# Длинные суставчатые руки с когтями.
	for s in [-1.0, 1.0]:
		var sd: float = s
		var arm: Array[Node3D] = _chain(_torso, Vector3(sd * 0.28, 1.45, 0.0), [0.75, 0.85, 0.3], 0.045)
		var tip: Node3D = arm[arm.size() - 1]
		for k in 3:
			_part(tip, _cyl(0.0, 0.025, 0.35), Vector3((k - 1) * 0.05, -0.15, 0.0), Vector3(PI + (k - 1) * 0.3, 0.0, (k - 1) * 0.4), _mat_accent)
		_add_limb("arm", sd, arm, [Vector3(0.15, 0.0, sd * 0.3), Vector3(0.35, 0.0, 0.0), Vector3(0.25, 0.0, 0.0)])

	# Тонкие ноги.
	for s in [-1.0, 1.0]:
		var sd: float = s
		var leg: Array[Node3D] = _chain(_rig, Vector3(sd * 0.14, 1.05, 0.0), [0.55, 0.55], 0.05)
		var foot: Node3D = leg[leg.size() - 1]
		_part(foot, _cyl(0.0, 0.03, 0.25), Vector3(0.0, 0.0, -0.1), Vector3(-PI * 0.5, 0.0, 0.0), _mat_accent)
		_add_limb("leg", sd, leg, [Vector3(0.0, 0.0, sd * 0.08), Vector3(0.1, 0.0, 0.0)])

	# Щупальца из спины.
	var bases: Array = [Vector3(0.1, 0.9, 0.08), Vector3(-0.12, 1.1, 0.08), Vector3(0.02, 1.3, 0.08)]
	for i in bases.size():
		var sd: float = 1.0 if i % 2 == 0 else -1.0
		var t: Array[Node3D] = _chain(_torso, bases[i], [0.24, 0.22, 0.2, 0.18, 0.16], 0.05)
		var rest: Array = [Vector3(-1.9, 0.0, sd * 0.6)]
		for j in t.size() - 1:
			rest.append(Vector3(-0.25, 0.0, sd * 0.1))
		_add_limb("tentacle", sd + i, t, rest)


func _add_limb(kind: String, side: float, joints: Array[Node3D], rest_poses: Array) -> void:
	# Последний узел цепочки — кончик (без анимации), остальные — суставы.
	var moving: Array = []
	var rest: Array = []
	var twitch: Array = []
	for i in joints.size() - 1:
		moving.append(joints[i])
		rest.append(rest_poses[mini(i, rest_poses.size() - 1)])
		twitch.append(Vector3.ZERO)
	_limbs.append({"kind": kind, "side": side, "joints": moving, "rest": rest, "twitch": twitch})


func _chain(parent: Node3D, origin: Vector3, lengths: Array, radius: float) -> Array[Node3D]:
	var joints: Array[Node3D] = []
	var p: Node3D = parent
	var pos: Vector3 = origin
	var rad: float = radius
	for l in lengths:
		var seg_len: float = l
		var j: Node3D = Node3D.new()
		j.position = pos
		p.add_child(j)
		_part(j, _sphere(rad * 1.4), Vector3.ZERO, Vector3.ZERO, _mat_accent)
		_part(j, _cyl(rad * 0.7, rad, seg_len), Vector3(0.0, -seg_len * 0.5, 0.0), Vector3.ZERO, _mat_body)
		joints.append(j)
		p = j
		pos = Vector3(0.0, -seg_len, 0.0)
		rad *= 0.8
	var tip: Node3D = Node3D.new()
	tip.position = pos
	p.add_child(tip)
	joints.append(tip)
	return joints


func _part(parent: Node3D, mesh: Mesh, pos: Vector3, rot: Vector3, mat: Material) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat
	parent.add_child(mi)


func _unshaded() -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color.BLACK
	return m


func _cyl(top: float, bottom: float, height: float) -> CylinderMesh:
	var m: CylinderMesh = CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = 8
	m.rings = 1
	return m


func _sphere(radius: float) -> SphereMesh:
	var m: SphereMesh = SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = 10
	m.rings = 6
	return m


func _box(size: Vector3) -> BoxMesh:
	var m: BoxMesh = BoxMesh.new()
	m.size = size
	return m
