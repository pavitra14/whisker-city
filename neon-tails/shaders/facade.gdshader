// Facades and roofs of the city's buildings.
// Vertex data from city_builder.gd:
//   UV.x  metres along the wall (walls) / world x (roofs)
//   UV.y  metres above the building's base (walls) / world z (roofs)
//   COLOR.r  building seed 0..1, COLOR.g 1 on roofs, COLOR.b building height / 64
// Look: an Indian city's painted plaster (lime-wash, pastel paints) aged by monsoons: grime near the ground,
// black water streaks below sills and parapets, tube-light and bulb windows at night, shop shutters at street level.
shader_type spatial;
render_mode cull_disabled;

global uniform float wetness;
global uniform float night;

uniform sampler2D plaster_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plaster_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plaster_rough : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roof_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roof_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float floor_height = 3.2;
uniform float window_pitch = 3.1;

varying vec3 world_pos;

const vec3 PAINTS[10] = vec3[](
	vec3(0.86, 0.82, 0.72), // lime-wash cream
	vec3(0.88, 0.74, 0.62), // salmon
	vec3(0.72, 0.80, 0.74), // mint
	vec3(0.70, 0.78, 0.86), // sky blue
	vec3(0.84, 0.76, 0.52), // ochre
	vec3(0.80, 0.80, 0.80), // white gone grey
	vec3(0.78, 0.60, 0.52), // terracotta
	vec3(0.86, 0.70, 0.76), // pink
	vec3(0.62, 0.62, 0.60), // bare concrete
	vec3(0.88, 0.86, 0.66)  // pale yellow
);

float hash11(float p) { p = fract(p * 0.1031); p *= p + 33.33; p *= p + p; return fract(p); }
float hash21(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1, 0)), u.x), mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) { float a = 0.5, s = 0.0; for (int i = 0; i < 4; i++) { s += a * vnoise(p); p *= 2.03; a *= 0.5; } return s; }

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float seed = COLOR.r;
	bool roof = COLOR.g > 0.75;
	bool trim = COLOR.g > 0.25 && !roof;
	vec2 uv = UV;
	vec3 paint = PAINTS[int(floor(seed * 9.99))];
	paint *= 0.9 + 0.2 * hash11(seed * 91.0);

	float rough = 0.88;
	vec3 nmap = vec3(0.5, 0.5, 1.0);
	float metal = 0.0;
	vec3 emit = vec3(0.0);
	vec3 col;

	if (trim) {
		// Concrete ledges and balcony walls: painted like the building, stained on top.
		vec2 tuv = uv / 2.4;
		col = paint * 0.95 * (texture(plaster_albedo, tuv).r / 0.62) * (0.8 + 0.2 * fbm(uv * 1.3));
		nmap = texture(plaster_normal, tuv).rgb;
		rough = 0.8;
	} else if (roof) {
		// Flat concrete roofs: stains, patches, puddles collect in the low spots.
		float n = fbm(uv * 0.35 + seed * 17.0);
		col = texture(roof_albedo, uv / 3.0).rgb * (0.75 + 0.35 * n);
		nmap = texture(roof_normal, uv / 3.0).rgb;
		float puddle = smoothstep(0.58, 0.62, fbm(uv * 0.22 + 3.0)) * wetness;
		col = mix(col, col * 0.35, puddle);
		rough = mix(0.9, 0.06, puddle);
	} else {
		float storey = floor(uv.y / floor_height);
		float fy = fract(uv.y / floor_height);
		float bay = floor(uv.x / window_pitch);
		float fx = fract(uv.x / window_pitch);
		float h_top = COLOR.b * 64.0;

		// Weathering: grime near the ground, streaks running down from sills and the parapet.
		float streak = fbm(vec2(uv.x * 2.7, uv.y * 0.18) + seed * 5.0);
		float drip = smoothstep(0.45, 0.85, streak) * (0.6 + 0.4 * smoothstep(h_top - 1.0, h_top - 6.0, uv.y));
		float grime = smoothstep(1.6, 0.0, uv.y) * 0.55 + drip * 0.5 + 0.15 * fbm(uv * 0.6);
		vec2 tuv = uv / 2.4 + vec2(seed * 7.0, 0.0);
		vec3 plaster = texture(plaster_albedo, tuv).rgb;
		float lum = dot(plaster, vec3(0.333));
		col = paint * (lum / 0.62) * (1.0 - clamp(grime, 0.0, 0.75));
		nmap = texture(plaster_normal, tuv).rgb;
		rough = texture(plaster_rough, tuv).g;
		// Parapet band at the top of the wall.
		if (uv.y > h_top - 0.9) { col *= 0.85; }

		bool ground_floor = storey < 1.0;
		if (ground_floor) {
			// Shops: roll-down steel shutters, or open lit shopfronts (more of them at night).
			float shop = hash21(vec2(bay, seed * 113.0));
			if (fy > 0.08 && fy < 0.78 && fx > 0.06 && fx < 0.94) {
				// Half-down shutters on some open shops.
				bool half = hash21(vec2(bay, seed * 5.0)) < 0.3 && fy > 0.55;
				if (shop < 0.4 + 0.15 * night && !half) {
					vec3 shopcol = mix(vec3(1.0, 0.72, 0.42), vec3(0.85, 0.95, 1.0), step(0.6, hash21(vec2(bay, seed))));
					// Inside the shop: shelves of goods, a counter, a bright tube light near the ceiling.
					float shelves = 1.0 - 0.5 * smoothstep(0.85, 0.95, fract(fy * 6.0));
					float goods = 0.4 + 0.6 * vnoise(vec2(uv.x * 7.0, fy * 30.0) + seed * 40.0);
					float tube = smoothstep(0.7, 0.76, fy) * (1.0 - smoothstep(0.76, 0.78, fy));
					vec3 inside = shopcol * shelves * goods * (0.35 + 0.65 * smoothstep(0.1, 0.75, fy));
					col = vec3(0.05);
					emit = (inside * 0.35 + shopcol * tube * 1.6) * (0.2 + 0.6 * night) * (0.6 + 0.4 * hash21(vec2(bay * 3.0, seed)));
					rough = 0.25;
				} else {
					// Corrugated roll-down shutter: anti-aliased ribs, rust and dirt streaks.
					float f = uv.y * 9.0;
					float w = fwidth(f);
					float ribs = smoothstep(0.5 - w, 0.5 + w, abs(fract(f) - 0.5) * 2.0);
					vec3 steel = mix(vec3(0.3, 0.31, 0.32), vec3(0.5, 0.51, 0.5), ribs);
					float rust = smoothstep(0.55, 0.8, fbm(vec2(uv.x * 1.5, uv.y * 0.6) + seed * 9.0));
					col = mix(steel, vec3(0.32, 0.18, 0.1), rust * 0.6) * (0.85 + 0.15 * fbm(vec2(uv.x * 6.0, uv.y * 0.5)));
					metal = 0.6;
					rough = 0.45;
				}
			}
		} else if (uv.y < h_top - 1.2) {
			// Upper floors: windows with grilles, some balconies' shadows, lit at night.
			float wtype = hash11(seed * 7.0);
			float ww = mix(0.28, 0.4, wtype);
			if (fy > 0.28 && fy < 0.78 && abs(fx - 0.5) < ww) {
				float lit = step(0.52, hash21(vec2(bay, storey) + seed * 31.0)) * night;
				vec3 light = mix(vec3(0.82, 0.95, 1.0), vec3(1.0, 0.7, 0.38), step(0.55, hash21(vec2(storey, bay) + seed)));
				col = vec3(0.04, 0.05, 0.06);
				rough = 0.08;
				metal = 0.2;
				emit = light * lit * (0.8 + 0.6 * hash21(vec2(bay, storey * 7.0)));
				// window grille
				float grille = step(0.9, fract(uv.x * 3.0)) + step(0.9, fract(uv.y * 3.0));
				col = mix(col, vec3(0.08), clamp(grille, 0.0, 1.0));
				emit *= 1.0 - 0.7 * clamp(grille, 0.0, 1.0);
			} else if (fy < 0.3 && fy > 0.22 && abs(fx - 0.5) < ww + 0.05) {
				col *= 0.7; // sill shadow
			}
		}
	}

	// Rain: wet surfaces darken and turn glossy; vertical faces stay a little rougher.
	float wet = wetness * (roof ? 1.0 : 0.75);
	col *= mix(1.0, 0.6, wet);
	rough = mix(rough, min(rough, 0.22), wet);

	NORMAL_MAP = nmap;
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = emit;
}
