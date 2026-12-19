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
const float BAY = 2.9; // StreetKit.BAY_M
varying vec4 edge; // CityBuilder: wall start along the perimeter, wall length, wall key, faces a street

uint pcg(uint v) {
	uint state = v * 747796405u + 2891336453u;
	uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
	return (word >> 22u) ^ word;
}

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

// Interior mapping: ray-trace a box room behind each window so rooms show depth, walls, floor and ceiling,
// shifting with parallax as the camera moves. cell: 0..1 across the bay and the storey; d: view ray in
// tangent space scaled to the room (x across, y up, z out of the wall).
const vec3 GOODS[8] = vec3[8](vec3(0.75, 0.08, 0.06), vec3(0.95, 0.72, 0.05), vec3(0.06, 0.25, 0.7), vec3(0.1, 0.5, 0.18),
	vec3(0.95, 0.4, 0.05), vec3(0.85, 0.85, 0.82), vec3(0.35, 0.2, 0.1), vec3(0.45, 0.12, 0.5));

vec3 goods(vec2 q, float rs) {
	// Shelves of packed goods: boards every 40 cm, rows of boxes, bottles and packets in strong colours.
	float row = floor(q.y * 7.0);
	float fy = fract(q.y * 7.0);
	float col_i = floor(q.x * (18.0 + 10.0 * hash11(row + rs)));
	float h = hash21(vec2(col_i, row) + rs * 40.0);
	vec3 c = GOODS[int(floor(h * 7.99))] * (0.3 + 0.7 * hash11(h * 31.0));
	c = mix(c, vec3(0.9, 0.85, 0.75), step(0.82, hash11(h * 7.0)) * 0.6); // labels, white packets
	float filled = step(fy, 0.55 + 0.35 * hash11(h * 3.0)) * step(0.12, fy);
	c = mix(vec3(0.05, 0.045, 0.04), c, filled); // dark gaps above the goods
	return mix(c, vec3(0.32, 0.27, 0.2), step(fy, 0.1)); // the shelf board
}

// What a shop sells decides what lines its walls: packed goods (kirana, medical), hanging cloth (tailor,
// saree shop), phones and posters on white (mobile repair), or a tiled eatery wall.
vec3 shop_wall_tex(vec2 q, float rs, float kind) {
	if (kind < 0.45) return goods(q, rs);
	if (kind < 0.65) {
		float strip = floor(q.x * 22.0);
		vec3 c = GOODS[int(floor(hash11(strip + rs * 9.0) * 7.99))] * (0.5 + 0.5 * hash11(strip * 3.0 + rs));
		float hang = step(fract(q.y * 1.6), 0.82 - 0.2 * hash11(strip + 1.0));
		return mix(vec3(0.08), c, hang);
	}
	if (kind < 0.82) {
		vec2 g = fract(q * vec2(10.0, 6.0));
		vec2 id = floor(q * vec2(10.0, 6.0));
		float item = step(0.15, g.x) * step(g.x, 0.6) * step(0.25, g.y) * step(g.y, 0.85) * step(0.35, hash21(id + rs));
		vec3 poster = GOODS[int(floor(hash21(floor(q * vec2(3.0, 2.0)) + rs) * 7.99))];
		return mix(mix(vec3(0.82), poster * 0.8, step(0.7, q.y) * step(0.5, hash11(rs * 4.0))), vec3(0.05, 0.05, 0.07), item);
	}
	vec2 t = fract(q * vec2(9.0, 9.0));
	// Eatery: half-height tiles, a painted wall above with a menu board, a steel counter shelf.
	vec3 tile = mix(vec3(0.42, 0.4, 0.36), vec3(0.22), step(0.92, max(t.x, t.y)));
	vec3 paintw = GOODS[int(floor(hash11(rs * 5.0) * 7.99))] * 0.35 + vec3(0.08);
	vec3 c = mix(tile, paintw, step(0.55, q.y));
	vec2 m = abs(q - vec2(0.5, 0.75));
	if (m.x < 0.22 && m.y < 0.1) c = mix(vec3(0.05, 0.12, 0.06), vec3(0.8), step(0.7, fract(q.y * 40.0)) * step(0.15, fract(q.x * 9.0)));
	return c;
}

vec3 room(vec2 cell, vec3 d, float rs, bool shop, out float light_mask) {
	d.z = min(d.z, -0.001);
	vec3 p = vec3(cell, 0.0);
	float tx = d.x > 0.0 ? (1.0 - p.x) / d.x : -p.x / min(d.x, -0.0001);
	float ty = d.y > 0.0 ? (1.0 - p.y) / d.y : -p.y / min(d.y, -0.0001);
	float tz = -1.0 / d.z;
	float t = min(tx, min(ty, tz));
	vec3 h = p + d * t;
	vec3 wall = PAINTS[int(floor(hash11(rs * 13.0) * 9.99))] * 0.8;
	vec3 c;
	light_mask = 1.0;
	if (t == tz) {
		c = wall;
		if (shop) {
			c = shop_wall_tex(h.xy, rs, fract(rs * 7.31));
		} else if (hash11(rs * 3.1) < 0.5) {
			// A picture, a calendar or a cupboard on the back wall.
			vec2 q = abs(h.xy - vec2(0.5 + 0.2 * (hash11(rs) - 0.5), 0.55));
			if (q.x < 0.12 && q.y < 0.16) c = PAINTS[int(floor(hash11(rs * 5.0) * 9.99))] * 0.5;
		}
	} else if (t == ty) {
		if (d.y < 0.0) {
			// Floor: stone or tiles.
			vec2 g = fract(h.xz * vec2(4.0, 4.0));
			c = mix(vec3(0.3, 0.27, 0.24), vec3(0.45, 0.42, 0.38), hash11(rs * 7.0)) * (0.8 + 0.2 * step(0.06, min(g.x, g.y)));
			light_mask = 0.7;
		} else {
			// Ceiling: a tube light near the window side and a ceiling fan in the middle.
			c = vec3(0.5, 0.49, 0.47);
			light_mask = 0.9;
			vec2 fp = vec2(h.x - 0.5, (h.z + 0.5) * 1.3);
			float ang = atan(fp.y, fp.x) + rs * 6.0;
			float blade = step(0.82, cos(ang * 3.0)) * step(length(fp), 0.32) + step(length(fp), 0.05);
			c = mix(c, vec3(0.12), clamp(blade, 0.0, 1.0));
			if (abs(h.z + 0.18) < 0.025 && abs(h.x - 0.5) < 0.28) { c = vec3(5.0); }
		}
	} else {
		c = shop ? shop_wall_tex(vec2(-h.z * 1.6, h.y), rs + 0.5, fract(rs * 7.31)) * 0.85 : wall * 0.8;
	}
	if (shop) {
		// The counter across the front of the shop: a glass display case, its goods lit from inside.
		float tc = -0.22 / d.z;
		vec3 hc = p + d * tc;
		if (tc < t && hc.y < 0.34 && hc.x > 0.04 && hc.x < 0.96) {
			c = mix(goods(vec2(hc.x * 0.6, hc.y * 1.3 + 0.1), rs + 3.0) * 1.2, vec3(0.25, 0.22, 0.18), step(0.3, hc.y));
			t = tc;
			h = hc;
			light_mask = 1.1;
		}
	}
	// Light falls off towards the back of the room.
	light_mask *= mix(1.0, 0.5, -h.z);
	return c;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	edge = CUSTOM0;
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
		float h_top = COLOR.b * 64.0;
		float local_x = uv.x - edge.x;
		float wall_len = edge.y;
		uint key = uint(edge.z + 0.5);
		uint cls = uint(edge.w + 0.5);
		// StreetKit.shop_wall(): most main-road walls are shopfronts, a third of side-street walls.
		bool street = cls > 0u && (pcg(key * 7u + 3u) % 100u) < (cls == 2u ? 85u : 35u);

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
		// Godot's binormal runs down the texture's V, our rooms run up: flip it.
		vec3 vt = vec3(dot(VIEW, TANGENT), -dot(VIEW, BINORMAL), dot(VIEW, NORMAL));
		float fres = pow(1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0), 4.0);

		if (street && storey < 1.0) {
			// Shopfronts, laid out exactly as StreetKit lays out its 3D shutters (same bays, same hash).
			float nb = floor((wall_len - 0.6) / BAY);
			float lx = local_x - (wall_len - nb * BAY) * 0.5;
			float bay = floor(lx / BAY);
			float fx = fract(lx / BAY);
			float oy = uv.y / 2.72;
			if (lx >= 0.0 && bay < nb && fx > 0.065 && fx < 0.935 && oy < 1.0) {
				// Same rule as StreetKit.bay_closed: a quarter shut all day, three quarters at night.
				bool closed = (pcg(key * 32u + uint(bay)) % 1000u) < (night > 0.5 ? 750u : 250u);
				if (closed) {
					col = vec3(0.06); // the 3D shutter stands here
					rough = 0.6;
				} else {
					float ox = (fx - 0.065) / 0.87;
					float rs = hash21(vec2(bay, seed * 77.0));
					float lm;
					vec3 d = -vt / vec3(BAY * 0.87, 2.72, 5.0);
					vec3 inside = room(vec2(ox, clamp(oy, 0.0, 1.0)), d, rs, true, lm);
					vec3 lamp = mix(vec3(1.0, 0.78, 0.5), vec3(0.88, 0.95, 1.0), step(0.55, rs));
					// By day the shop is open to the street: daylight and tube lights both reach the goods.
					col = mix(inside * mix(0.85, 0.35, night), vec3(0.03), fres);
					emit = inside * lamp * lm * (0.35 + 0.27 * night);
					rough = 0.12;
					// A strip of tube light on the lintel, and a steel frame around the opening.
					if (oy > 0.965) { emit = lamp * (0.6 + 2.4 * night); col = vec3(0.9); }
					if (fx < 0.08 || fx > 0.92) { col = vec3(0.12); emit = vec3(0.0); metal = 0.6; rough = 0.5; }
				}
			} else if (lx >= 0.0 && bay < nb && oy >= 1.0 && oy < 1.08) {
				col = vec3(0.1); // shutter box line
			}
		} else if (uv.y < h_top - 1.2) {
			// Windows, centred on each wall so no window is cut by a corner. Real rooms behind glass,
			// iron grilles, frames; some rooms lit (tube or bulb), some curtained, a ceiling fan in each.
			float nw = floor(wall_len / window_pitch);
			float lx = local_x - (wall_len - nw * window_pitch) * 0.5;
			float bay = floor(lx / window_pitch);
			float fx = fract(lx / window_pitch);
			float wtype = hash11(seed * 7.0);
			float ww = mix(0.22, 0.36, wtype);
			float wx = abs(fx - 0.5);
			bool has = lx >= 0.0 && bay < nw && hash21(vec2(bay * 1.37 + seed * 17.0, storey * 2.1 + seed * 9.0)) > 0.07;
			if (has && fy > 0.26 && fy < 0.8 && wx < ww + 0.03) {
				if (wx > ww || fy < 0.28 || fy > 0.78) {
					col = mix(vec3(0.2), paint, 0.5) * 0.7; // frame
					rough = 0.6;
				} else {
					float rs = hash21(vec2(bay, storey) + seed * 31.0);
					vec3 d = -vt / vec3(window_pitch, floor_height, 4.0);
					float lm;
					vec3 inside = room(vec2(fx, fy), d, rs, false, lm);
					float lit = step(0.62, hash21(vec2(bay * 1.7, storey) + seed * 3.0));
					vec3 lamp = mix(vec3(0.85, 0.95, 1.0), vec3(1.0, 0.68, 0.38), step(0.55, rs));
					// Curtains drawn across part of some windows, glowing when the room is lit.
					float cw = ww * (0.3 + 0.7 * hash11(rs * 2.0));
					float curtain = step(0.55, hash11(rs * 9.0)) * step(abs(fx - 0.5), cw);
					vec3 cc = PAINTS[int(floor(hash11(rs * 17.0) * 9.99))] * vec3(1.0, 0.8, 0.7);
					float folds = 0.8 + 0.2 * sin((fx - 0.5) * window_pitch * 22.0 + rs * 10.0);
					float day = 1.0 - night;
					col = mix(inside * 0.16 * day, vec3(0.015), fres) + vec3(0.008);
					emit = inside * lamp * lm * lit * night * 0.4 * (1.0 - fres * 0.8);
					col = mix(col, cc * folds * 0.35, curtain);
					emit = mix(emit, cc * folds * lamp * lit * night * 0.22, curtain);
					rough = mix(0.04, 0.9, curtain);
					metal = 0.0;
					// Iron window grille: vertical bars every 12 cm, two cross bars.
					float bx = fract((fx - 0.5) * window_pitch / 0.12);
					float grille = step(0.88, bx) + step(0.96, fract(fy * 3.0));
					grille = clamp(grille, 0.0, 1.0) * step(0.5, hash11(seed * 23.0) + 0.3);
					col = mix(col, vec3(0.06, 0.07, 0.07), grille);
					emit *= 1.0 - grille;
					rough = mix(rough, 0.5, grille);
					metal = mix(metal, 0.7, grille);
				}
			} else if (has && fy < 0.26 && fy > 0.2 && wx < ww + 0.06) {
				col *= 0.7; // sill and its shadow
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
