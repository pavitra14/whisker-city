// Terrain: streets and lanes near buildings, open dusty ground (maidan) away from them.
// Monsoon puddles with rain ripples; wet tarmac mirrors the neon through screen-space reflections.
shader_type spatial;

global uniform float wetness;
global uniform float night;

uniform sampler2D built_mask : hint_default_black, filter_linear;
uniform sampler2D asphalt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_rough : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 slice_origin = vec2(-800.0, -800.0);
uniform float slice_size = 1600.0;

varying vec3 world_pos;

float hash21(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1, 0)), u.x), mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) { float a = 0.5, s = 0.0; for (int i = 0; i < 5; i++) { s += a * vnoise(p); p *= 2.07; a *= 0.5; } return s; }

// Expanding rings where raindrops land, on a jittered grid.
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
	float built = texture(built_mask, (p - slice_origin) / slice_size).r;

	// Tarmac: dark aggregate with patches; lanes and gutters lighter and dustier.
	float n = fbm(p * 0.08);
	vec2 tuv = p / 4.0;
	vec3 tar = texture(asphalt_albedo, tuv).rgb * (0.75 + 0.4 * n);
	// Open ground: dusty laterite and patchy grass.
	vec3 dirt = texture(mud_albedo, p / 5.0).rgb * mix(vec3(1.0, 0.85, 0.7), vec3(0.7, 0.85, 0.5), smoothstep(0.4, 0.7, fbm(p * 0.03 + 9.0)));
	float streets = smoothstep(0.15, 0.6, built);
	vec3 col = mix(dirt, tar, streets);
	float rough = mix(0.95, texture(asphalt_rough, tuv).g, streets);
	vec3 nm = mix(texture(mud_normal, p / 5.0).rgb, texture(asphalt_normal, tuv).rgb, streets);

	// Monsoon puddles in the low spots of the road surface and the ground.
	float pud = smoothstep(0.55, 0.6, fbm(p * 0.05 + 2.0) + 0.15 * vnoise(p * 0.7)) * wetness;
	float wet = clamp(wetness * 0.8 + pud, 0.0, 1.0);
	col *= mix(1.0, 0.45, wet);
	rough = mix(rough, 0.18, wetness);
	rough = mix(rough, 0.02, pud);

	float rip = ripples(p * 3.0, TIME) * pud;
	nm = mix(nm, vec3(0.5, 0.5, 1.0), pud);
	// Specular anti-aliasing: far away, the grain of the tarmac is smaller than a pixel and a wet, glossy
	// surface turns it into sparkling noise. Flatten the detail and widen the highlight with distance.
	float far = smoothstep(6.0, 40.0, length(world_pos - CAMERA_POSITION_WORLD));
	float grain = clamp(length(fwidth(nm)) * 6.0, 0.0, 1.0);
	nm = mix(nm, vec3(0.5, 0.5, 1.0), max(far * 0.85, grain * 0.7) * (1.0 - pud));
	rough = max(rough, mix(rough, 0.55, max(far, grain)) * (1.0 - pud * 0.6));
	rip *= 1.0 - far;
	NORMAL_MAP = clamp(nm + vec3(rip * 0.05, rip * 0.05, 0.0), 0.0, 1.0);
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.5;
}
