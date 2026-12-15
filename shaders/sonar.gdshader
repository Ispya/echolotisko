// Шейдер стен/пола: всё чёрное, пока не пройдёт волна сонара.
shader_type spatial;
render_mode unshaded;

uniform vec3 sonar_origin = vec3(0.0, -1000.0, 0.0);
uniform float sonar_radius = 0.0;
uniform float sonar_fade = 0.0;
uniform vec3 player_pos = vec3(0.0);
uniform vec4 wave_color : source_color = vec4(0.15, 1.0, 0.85, 1.0);

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Сетка 1×1 м на поверхностях — так стены «читаются» в свете волны.
	vec3 g = abs(fract(world_pos + 0.5) - 0.5) + abs(world_normal) * 10.0;
	float line = 1.0 - smoothstep(0.0, 0.035, min(g.x, min(g.y, g.z)));

	// Яркий фронт волны + слабое послесвечение внутри неё.
	float d = distance(world_pos, sonar_origin);
	float front = 1.0 - smoothstep(0.0, 1.0, abs(d - sonar_radius));
	float inside = 1.0 - smoothstep(sonar_radius - 0.5, sonar_radius, d);
	float atten = clamp(1.0 - d / 32.0, 0.15, 1.0);
	float wave = (front * (1.2 + line) + inside * (0.08 + line * 0.6)) * sonar_fade * atten;

	// Едва заметный отсвет вокруг самого игрока.
	float near = 1.0 - smoothstep(0.5, 3.5, distance(world_pos, player_pos));
	float glow = near * (0.03 + line * 0.08);

	ALBEDO = wave_color.rgb * (wave + glow);
}
