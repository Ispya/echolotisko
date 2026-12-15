extends RefCounted
## Процедурные звуки без файлов: Sfx.play(узел, "scream").
## Виды: click, beep, hiss, rumble, scream.

const RATE: float = 22050.0


static func play(parent: Node, kind: String, volume_db: float = 0.0) -> void:
	var length: float = 0.3
	match kind:
		"click":
			length = 0.15
		"beep":
			length = 0.3
		"hiss":
			length = 1.2
		"rumble":
			length = 2.5
		"scream":
			length = 1.5
	var gen: AudioStreamGenerator = AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = length + 0.3
	var p: AudioStreamPlayer = AudioStreamPlayer.new()
	p.stream = gen
	p.volume_db = volume_db
	parent.add_child(p)
	p.play()
	var pb: AudioStreamGeneratorPlayback = p.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb != null:
		var n: int = mini(pb.get_frames_available(), int(RATE * length))
		var frames: PackedVector2Array = PackedVector2Array()
		frames.resize(n)
		for i in n:
			var s: float = _sample(kind, float(i) / RATE, length)
			frames[i] = Vector2(s, s)
		pb.push_buffer(frames)
	p.get_tree().create_timer(length + 0.5).timeout.connect(p.queue_free)


static func _saw(freq: float, t: float) -> float:
	return 2.0 * fposmod(freq * t, 1.0) - 1.0


static func _sample(kind: String, t: float, length: float) -> float:
	var noise: float = randf() * 2.0 - 1.0
	match kind:
		"click":
			return noise * exp(-t * 60.0) * 0.7 + sin(TAU * 180.0 * t) * exp(-t * 30.0) * 0.4
		"beep":
			return sin(TAU * 880.0 * t) * exp(-t * 9.0) * 0.4
		"hiss":
			return noise * 0.3 * minf(t / 0.05, 1.0) * clampf((length - t) / 0.4, 0.0, 1.0)
		"rumble":
			var env: float = minf(t / 0.4, 1.0) * clampf((length - t) / 0.8, 0.0, 1.0)
			return (sin(TAU * 45.0 * t) * 0.5 + sin(TAU * 90.7 * t) * 0.3 + noise * 0.15) * env
		"scream":
			# Удар + диссонансный скрежет из расстроенных «пил» + шум.
			var hit_env: float = minf(t / 0.01, 1.0) * clampf((length - t) / 0.35, 0.0, 1.0)
			var wob: float = sin(TAU * 7.0 * t) * 30.0
			var screech: float = _saw(380.0 + wob, t) + _saw(403.0 - wob, t) * 0.8 + _saw(571.0 + wob * 1.5, t) * 0.6 + _saw(1130.0, t) * 0.3
			var hit: float = sin(TAU * 55.0 * t) * exp(-t * 10.0) * 0.9
			return clampf((screech * 0.25 + noise * 0.35 * exp(-t * 1.5) + hit) * hit_env, -1.0, 1.0)
	return 0.0
