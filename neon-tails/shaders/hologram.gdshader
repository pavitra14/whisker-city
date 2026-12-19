// Rooftop holographic advert: scanlines, flicker, a slow animated pattern, fading at the edges.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec4 tint : source_color = vec4(1.0, 0.1, 0.6, 1.0);
uniform float seed = 0.0;
uniform float energy = 3.5;

float hash(float p) { return fract(sin(p * 127.1) * 43758.5453); }

void fragment() {
	vec2 uv = UV;
	float t = TIME + seed * 50.0;
	float edge = smoothstep(0.0, 0.08, uv.x) * smoothstep(1.0, 0.92, uv.x) * smoothstep(0.0, 0.1, uv.y) * smoothstep(1.0, 0.9, uv.y);
	float scan = 0.65 + 0.35 * sin(uv.y * 220.0 + t * 6.0);
	// Abstract advert: concentric rings and a sweeping bar (no real brand).
	vec2 c = uv - vec2(0.3, 0.5);
	float rings = smoothstep(0.02, 0.0, abs(fract(length(c) * 6.0 - t * 0.4) - 0.5) - 0.12) * step(length(c), 0.32);
	float bars = step(0.55, uv.x) * step(abs(uv.y - 0.5 - 0.15 * sin(floor(uv.x * 8.0) + t)), 0.06 + 0.04 * hash(floor(uv.x * 8.0)));
	float frame = step(uv.x, 0.012) + step(0.988, uv.x) + step(uv.y, 0.02) + step(0.98, uv.y);
	float flicker = 0.85 + 0.15 * step(0.97, hash(floor(t * 12.0)));
	float a = clamp(rings + bars * 0.8 + frame + 0.12, 0.0, 1.0) * edge * scan * flicker;
	ALBEDO = tint.rgb * energy * a;
	ALPHA = a;
}
