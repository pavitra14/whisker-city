// Carriageways: scanned asphalt, worn white lane markings, patches, tyre polish along the wheel tracks,
// monsoon puddles with rain ripples. UV.x 0..1 across, UV.y metres along. COLOR.r lanes/8, COLOR.g one-way,
// COLOR.b 1 on main roads.
shader_type spatial;

global uniform float wetness;

uniform sampler2D asphalt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_rough : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 world_pos;

float hash21(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1, 0)), u.x), mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) { float a = 0.5, s = 0.0; for (int i = 0; i < 4; i++) { s += a * vnoise(p); p *= 2.07; a *= 0.5; } return s; }

float ripples(vec2 p, float t) {
	vec2 cell = floor(p);
	float r = 0.0;
	for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
		vec2 c = cell + vec2(float(x), float(y));
		vec2 o = vec2(hash21(c), hash21(c + 7.1));
		float phase = fract(t * 0.9 + hash21(c + 3.3));
		float d = length(p - c - o);
		r += sin(clamp((d - phase * 0.8) * 40.0, -3.14, 3.14)) * (1.0 - phase) * step(d, phase * 0.8 + 0.08);
	}
	return r;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	vec2 tuv = p / 4.0;
	float across = UV.x;
	float along = UV.y;
	float lanes = max(1.0, floor(COLOR.r * 8.0 + 0.5));
	bool is_main = COLOR.b > 0.5;

	vec3 col = texture(asphalt_albedo, tuv).rgb;
	float rough = texture(asphalt_rough, tuv).g;
	vec3 nm = texture(asphalt_normal, tuv).rgb;
	// Patched repairs and faded older surface.
	float patched = smoothstep(0.62, 0.64, fbm(p * 0.07 + 11.0));
	col = mix(col, col * vec3(0.7, 0.7, 0.72), patched);
	col *= 0.85 + 0.3 * fbm(p * 0.03);
	// Tyre polish: darker, smoother bands where wheels run (two per lane).
	float lane_pos = fract(across * lanes);
	float track = smoothstep(0.12, 0.0, abs(lane_pos - 0.3)) + smoothstep(0.12, 0.0, abs(lane_pos - 0.7));
	col *= 1.0 - 0.18 * track;
	rough -= 0.12 * track;
	// Dust and grit along the kerbs.
	float edge = min(across, 1.0 - across);
	col = mix(col, vec3(0.32, 0.28, 0.24), smoothstep(0.08, 0.0, edge) * 0.6 * (1.0 - wetness * 0.5));

	// Markings: worn white dashed lane lines; solid edge lines on main roads.
	float wear = smoothstep(0.25, 0.75, fbm(vec2(along * 0.8, across * 30.0)));
	float mark = 0.0;
	for (float k = 1.0; k < 8.0; k += 1.0) {
		if (k >= lanes) break;
		float dist = abs(across - k / lanes) * lanes * 3.5; // metres-ish
		float dash = step(fract(along / 6.0), 0.5);
		mark = max(mark, smoothstep(0.08, 0.05, dist) * dash);
	}
	if (is_main) {
		float e = min(across, 1.0 - across) * lanes * 3.5;
		mark = max(mark, smoothstep(0.42, 0.38, e) * smoothstep(0.24, 0.28, e));
	}
	mark *= wear;
	col = mix(col, vec3(0.78, 0.78, 0.74), mark);
	rough = mix(rough, 0.55, mark);

	// Monsoon: darker, glossy, puddles in the dips with ripples.
	float pud = smoothstep(0.56, 0.6, fbm(p * 0.09 + 2.0) + 0.2 * (1.0 - edge * 2.0)) * wetness;
	col *= mix(1.0, 0.5, wetness);
	rough = mix(rough, 0.15, wetness * 0.9);
	rough = mix(rough, 0.02, pud);
	col = mix(col, col * 0.6, pud);
	float rip = ripples(p * 3.0, TIME) * pud;
	nm = mix(nm, vec3(0.5, 0.5, 1.0), pud);
	NORMAL_MAP = clamp(nm + vec3(rip * 0.05, rip * 0.05, 0.0), 0.0, 1.0);
	ALBEDO = col;
	ROUGHNESS = clamp(rough, 0.02, 1.0);
}
