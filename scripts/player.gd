extends CharacterBody3D
## Дайвер: ходьба с инерцией, кислород, сонар, взаимодействие лучом.

signal interact_requested(target: Node)

const WALK_SPEED: float = 2.6
const SPRINT_SPEED: float = 4.6
const ACCEL: float = 5.0
const GRAVITY: float = 9.8
const MOUSE_SENS: float = 0.0025
const EYE_HEIGHT: float = 1.6

const MAX_OXYGEN: float = 100.0
const OXYGEN_DRAIN: float = 1.0
const OXYGEN_DRAIN_SPRINT: float = 2.5

const SONAR_COOLDOWN: float = 2.5
const SONAR_MAX_RADIUS: float = 28.0
const SONAR_GROW_TIME: float = 1.5
const SONAR_FADE_TIME: float = 1.5
const SONAR_SOUND_RADIUS: float = 30.0

const STEP_INTERVAL: float = 0.5
const WALK_NOISE: float = 3.5
const SPRINT_NOISE: float = 12.0

var oxygen: float = MAX_OXYGEN
var sonar_cooldown_left: float = 0.0
var sonar_material: ShaderMaterial
var hovered: Node = null
var shake: float = 0.0
var alive: bool = true

var _camera: Camera3D
var _ray: RayCast3D
var _ping: AudioStreamPlayer
var _pitch: float = 0.0
var _bob_time: float = 0.0
var _step_timer: float = 0.0
var _sonar_time: float = -1.0
var _turn_active: bool = false
var _turn_yaw: float = 0.0
var _turn_pitch: float = 0.0


func _ready() -> void:
	var shape: CapsuleShape3D = CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.8
	var col: CollisionShape3D = CollisionShape3D.new()
	col.shape = shape
	col.position.y = 0.9
	add_child(col)

	_camera = Camera3D.new()
	_camera.position.y = EYE_HEIGHT
	_camera.fov = 75.0
	_camera.near = 0.05
	_camera.far = 120.0
	add_child(_camera)
	_camera.make_current()

	_ray = RayCast3D.new()
	_ray.target_position = Vector3(0.0, 0.0, -3.0)
	_ray.add_exception(self)
	_camera.add_child(_ray)

	var gen: AudioStreamGenerator = AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.8
	_ping = AudioStreamPlayer.new()
	_ping.stream = gen
	_ping.volume_db = -6.0
	add_child(_ping)

	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if not alive:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		rotate_y(-mm.relative.x * MOUSE_SENS)
		_pitch = clampf(_pitch - mm.relative.y * MOUSE_SENS, -1.4, 1.4)
		_camera.rotation.x = _pitch
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	_update_sonar(delta)
	_update_shake(delta)
	_update_turn(delta)
	if not alive:
		return

	# --- Движение с инерцией тяжёлого скафандра ---
	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var moving: bool = input_dir.length() > 0.1
	var sprinting: bool = moving and Input.is_action_pressed("sprint")
	var speed: float = SPRINT_SPEED if sprinting else WALK_SPEED
	var dir: Vector3 = (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	var k: float = clampf(ACCEL * delta, 0.0, 1.0)
	velocity.x = lerpf(velocity.x, dir.x * speed, k)
	velocity.z = lerpf(velocity.z, dir.z * speed, k)
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	move_and_slide()

	# --- Покачивание камеры ---
	var flat_speed: float = Vector2(velocity.x, velocity.z).length()
	if flat_speed > 0.3:
		_bob_time += delta * flat_speed * 2.2
	_camera.position.y = EYE_HEIGHT + sin(_bob_time) * 0.045
	_camera.position.x = cos(_bob_time * 0.5) * 0.03

	# --- Шум шагов ---
	if moving:
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = STEP_INTERVAL
			if sprinting:
				GameEvents.sound_emitted.emit(global_position, SPRINT_NOISE, 0.6)
			else:
				GameEvents.sound_emitted.emit(global_position, WALK_NOISE, 0.2)

	# --- Кислород ---
	oxygen -= (OXYGEN_DRAIN_SPRINT if sprinting else OXYGEN_DRAIN) * delta
	if oxygen <= 0.0:
		oxygen = 0.0
		GameEvents.player_died.emit("oxygen")
		return

	# --- Сонар ---
	sonar_cooldown_left = maxf(sonar_cooldown_left - delta, 0.0)
	if Input.is_action_just_pressed("sonar") and sonar_cooldown_left <= 0.0:
		_fire_sonar()

	# --- Взаимодействие ---
	hovered = null
	var hit: Object = _ray.get_collider()
	if hit is Node and (hit as Node).has_meta("item_type"):
		hovered = hit as Node
	if hovered != null and Input.is_action_just_pressed("interact"):
		interact_requested.emit(hovered)


func _fire_sonar() -> void:
	sonar_cooldown_left = SONAR_COOLDOWN
	_sonar_time = 0.0
	GameEvents.sonar_pulse_id += 1
	GameEvents.sonar_active = true
	GameEvents.sonar_origin = global_position + Vector3(0.0, 1.5, 0.0)
	GameEvents.sound_emitted.emit(global_position, SONAR_SOUND_RADIUS, 1.0)
	_play_ping()


func _update_sonar(delta: float) -> void:
	var radius: float = 0.0
	var fade: float = 0.0
	if _sonar_time >= 0.0:
		_sonar_time += delta
		var grow: float = clampf(_sonar_time / SONAR_GROW_TIME, 0.0, 1.0)
		radius = SONAR_MAX_RADIUS * (1.0 - pow(1.0 - grow, 2.0))
		fade = 1.0
		if _sonar_time > SONAR_GROW_TIME:
			fade = 1.0 - (_sonar_time - SONAR_GROW_TIME) / SONAR_FADE_TIME
		if _sonar_time >= SONAR_GROW_TIME + SONAR_FADE_TIME:
			_sonar_time = -1.0
			fade = 0.0
			GameEvents.sonar_active = false
	GameEvents.sonar_radius = radius
	if sonar_material != null:
		sonar_material.set_shader_parameter("sonar_origin", GameEvents.sonar_origin)
		sonar_material.set_shader_parameter("sonar_radius", radius)
		sonar_material.set_shader_parameter("sonar_fade", clampf(fade, 0.0, 1.0))
		sonar_material.set_shader_parameter("player_pos", global_position + Vector3(0.0, 1.0, 0.0))


func _update_shake(delta: float) -> void:
	shake = maxf(shake - delta, 0.0)
	_camera.h_offset = randf_range(-shake, shake) * 0.3
	_camera.v_offset = randf_range(-shake, shake) * 0.3
	_camera.rotation.z = randf_range(-shake, shake) * 0.08


## Скример: резко развернуть взгляд к точке (голове монстра).
func face_point(point: Vector3) -> void:
	var dir: Vector3 = point - _camera.global_position
	_turn_yaw = atan2(-dir.x, -dir.z)
	_turn_pitch = clampf(atan2(dir.y, Vector2(dir.x, dir.z).length()), -1.4, 1.4)
	_turn_active = true


func get_camera() -> Camera3D:
	return _camera


func _update_turn(delta: float) -> void:
	if not _turn_active:
		return
	var k: float = clampf(25.0 * delta, 0.0, 1.0)
	rotation.y = lerp_angle(rotation.y, _turn_yaw, k)
	_pitch = lerpf(_pitch, _turn_pitch, k)
	_camera.rotation.x = _pitch


func _play_ping() -> void:
	# Процедурный «пинг» сонара — без звуковых файлов.
	_ping.play()
	var pb: AudioStreamGeneratorPlayback = _ping.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb == null:
		return
	var rate: float = 22050.0
	var frames: int = mini(pb.get_frames_available(), int(rate * 0.7))
	for i in frames:
		var t: float = float(i) / rate
		var s: float = sin(TAU * 1100.0 * t) * exp(-t * 6.0) * 0.4
		if t > 0.3:
			var te: float = t - 0.3
			s += sin(TAU * 1100.0 * te) * exp(-te * 8.0) * 0.12
		pb.push_frame(Vector2(s, s))
