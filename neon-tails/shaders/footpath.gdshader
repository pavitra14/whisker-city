// Footpaths and kerbs. Paving: worn concrete tiles. Kerbs (UV.x >= 2): painted in alternating black and
// yellow blocks, chipped and dirty, as on Indian city roads.
shader_type spatial;

global uniform float wetness;

uniform sampler2D paving_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D paving_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 world_pos;

float hash21(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1, 0)), u.x), mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), u.x), u.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 col;
	float rough;
	vec3 nm = vec3(0.5, 0.5, 1.0);
	if (UV.x >= 1.99) {
		// Kerb face: 1 m painted blocks, black and yellow.
		float block = floor(UV.y / 1.0);
		bool yellow = mod(block, 2.0) < 1.0;
		col = yellow ? vec3(0.78, 0.62, 0.1) : vec3(0.05, 0.05, 0.05);
		float chip = step(0.82, vnoise(vec2(UV.y * 4.0, UV.x * 20.0)));
		col = mix(col, vec3(0.45, 0.44, 0.42), chip);
		col *= 0.75 + 0.25 * vnoise(world_pos.xz * 3.0);
		rough = 0.7;
	} else {
		vec2 p = world_pos.xz;
		col = texture(paving_albedo, p / 1.6).rgb * 0.9;
		nm = texture(paving_normal, p / 1.6).rgb;
		// Tile joints every 0.6 m.
		vec2 g = abs(fract(p / 0.6) - 0.5);
		float joint = smoothstep(0.47, 0.49, max(g.x, g.y));
		col *= 1.0 - 0.45 * joint;
		col *= 0.8 + 0.35 * vnoise(floor(p / 0.6) * 1.7);
		rough = 0.85;
	}
	col *= mix(1.0, 0.6, wetness);
	rough = mix(rough, 0.25, wetness);
	ALBEDO = col;
	ROUGHNESS = rough;
	NORMAL_MAP = nm;
}
