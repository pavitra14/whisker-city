class_name StreetLife
extends Node3D
## Signs and light at street level: shop boards, neon tubes, rooftop holograms and the lamps that throw their
## colour onto wet tarmac and into the fog. Placed from the real building footprints, deterministic per slice.

const SHOP_NAMES := [
	"CHAI POINT", "NARMADA SWEETS", "PAAN CORNER", "MOBILE REPAIR", "GUPTA GENERAL STORE", "RAJ TAILORS",
	"NAMKEEN BHANDAR", "PHOTO STUDIO", "CYBER CAFE 2089", "AYURVEDIC CLINIC", "JUICE CENTRE", "SAREE PALACE",
	"MEDICAL STORE", "AUTO PARTS", "BHOJANALAYA", "DHABA", "XEROX & PRINT", "CHAT BHANDAR", "IMPLANT CLINIC",
	"CHIP DOCTOR", "NEURAL TUNING", "KULHAD CHAI", "BATTERY SWAP", "DRONE PARTS", "SYNTH LASSI",
]
const NEON := [
	Color(1.0, 0.1, 0.55), Color(0.1, 0.85, 1.0), Color(1.0, 0.55, 0.1), Color(0.6, 0.2, 1.0),
	Color(0.2, 1.0, 0.45), Color(1.0, 0.9, 0.3),
]
const BOARD := [Color(0.85, 0.12, 0.1), Color(0.95, 0.75, 0.1), Color(0.1, 0.35, 0.75), Color(0.1, 0.55, 0.3), Color(0.92, 0.92, 0.9)]

@export var sign_chance := 0.32
@export var max_lights := 64
@export var max_signs := 700
@export var sign_radius := 300.0

## Set by main: real poles and lamps come from StreetKit, which also says which walls face a street.
var kit: StreetKit

var _rng := RandomNumberGenerator.new()
var _light_spots: Array[Dictionary] = []
var _pole_tops: Array[Vector3] = []
var _lights: Array[OmniLight3D] = []
var _signs := 0


func populate(city: CityBuilder, near: Vector3, radius: float) -> void:
	_rng.seed = 2089
	var holo_mat := ShaderMaterial.new()
	holo_mat.shader = load("res://shaders/hologram.gdshader")
	for i in city.footprints.size():
		var ring: PackedVector2Array = city.footprints[i]
		var h := city.heights[i]
		var base := city.bases[i]
		var c := Vector2.ZERO
		for v in ring:
			c += v
		c /= ring.size()
		if c.distance_to(Vector2(near.x, near.z)) > radius:
			continue
		for e in ring.size():
			var a := ring[e]
			var b := ring[(e + 1) % ring.size()]
			var len := a.distance_to(b)
			var roll := _rng.randf()
			if len < 3.5:
				continue
			var n := Vector2((b - a).y, -(b - a).x).normalized()
			if n.dot((a + b) * 0.5 - c) < 0.0:
				n = -n
			# Only walls that face a street. Every shopfront gets its board (as on any Indian market street);
			# other street walls now and then.
			if kit:
				var cls := kit.street_class(a, b, n)
				if cls == 0:
					continue
				var shop := StreetKit.shop_wall(i * 64 + mini(e, 63), cls)
				if roll > (0.9 if shop else sign_chance * 0.5) or _signs >= max_signs:
					continue
				if c.distance_to(Vector2(near.x, near.z)) > sign_radius:
					continue
				_signs += 1
			else:
				if roll > sign_chance:
					continue
				var front := (a + b) * 0.5 + n * 6.0
				if city.ground_height(front.x, front.y) - base > 2.5:
					continue
			_add_shop_sign(a, b, n, base, len)
			if not kit and _rng.randf() < 0.45 and roll < sign_chance:
				_add_street_lamp((a + b) * 0.5 + n * 2.6, n, city.ground_height((a + b).x * 0.5 + n.x * 2.6, (a + b).y * 0.5 + n.y * 2.6))
		if h > 13.0 and _rng.randf() < 0.35:
			_add_hologram(ring, c, base + h, holo_mat)
		if h > 9.0 and _rng.randf() < 0.25:
			_add_corner_tube(ring, base, h)
	if kit:
		_light_spots.append_array(kit.light_spots)
	_place_lights(near)
	if not kit:
		_string_wires()


func _add_shop_sign(a: Vector2, b: Vector2, n: Vector2, base: float, len: float) -> void:
	var mid := (a + b) * 0.5 + n * 0.12
	var dir := (b - a).normalized()
	var width := minf(len - 0.6, _rng.randf_range(2.6, 6.0))
	var y := base + _rng.randf_range(3.45, 3.85) # above the shutter box
	var basis := Basis(Vector3(dir.x, 0, dir.y), Vector3.UP, Vector3(n.x, 0, n.y))
	var neon := _rng.randf() < 0.55
	var text: String = SHOP_NAMES[_rng.randi() % SHOP_NAMES.size()]

	var board := MeshInstance3D.new()
	var q := BoxMesh.new()
	q.size = Vector3(width, 0.75, 0.08)
	board.mesh = q
	var bm := StandardMaterial3D.new()
	var bc: Color = BOARD[_rng.randi() % BOARD.size()]
	bm.albedo_color = Color(0.04, 0.04, 0.05) if neon else bc
	bm.roughness = 0.35
	board.material_override = bm
	board.transform = Transform3D(basis, Vector3(mid.x, y, mid.y))
	add_child(board)

	var label := Label3D.new()
	label.text = text
	label.font_size = 64
	label.pixel_size = 0.0055 * minf(1.0, width / (text.length() * 0.36))
	label.outline_size = 0
	label.shaded = false
	label.double_sided = false
	var col: Color = NEON[_rng.randi() % NEON.size()] if neon else Color(1, 1, 1)
	label.modulate = col * (4.0 if neon else 1.2)
	label.transform = Transform3D(basis, Vector3(mid.x, y, mid.y) + Vector3(n.x, 0, n.y) * 0.06)
	add_child(label)
	_light_spots.append({"pos": Vector3(mid.x, y - 0.4, mid.y) + Vector3(n.x, 0, n.y) * 1.2,
		"color": col if neon else Color(1.0, 0.82, 0.6), "energy": 2.2 if neon else 1.2})


## A roadside pole with an arm and a lamp: old sodium (orange) or new LED (cold white), as on Indian streets.
func _add_street_lamp(at: Vector2, facing: Vector2, ground: float) -> void:
	var sodium := _rng.randf() < 0.55
	var pole := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.06
	cm.bottom_radius = 0.09
	cm.height = 7.5
	pole.mesh = cm
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(0.22, 0.24, 0.24)
	pm.metallic = 0.7
	pm.roughness = 0.45
	pole.material_override = pm
	pole.position = Vector3(at.x, ground + 3.75, at.y)
	_pole_tops.append(Vector3(at.x, ground + 6.6, at.y))
	add_child(pole)
	var head := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.35, 0.12, 0.9)
	head.mesh = bm
	var hm := StandardMaterial3D.new()
	var col := Color(1.0, 0.55, 0.18) if sodium else Color(0.85, 0.92, 1.0)
	hm.albedo_color = Color(0.1, 0.1, 0.1)
	hm.emission_enabled = true
	hm.emission = col
	hm.emission_energy_multiplier = 6.0
	head.material_override = hm
	var out := Vector3(-facing.x, 0, -facing.y) * 1.0
	var hp := Vector3(at.x, ground + 7.4, at.y) + out
	head.transform = Transform3D(Basis.looking_at(out.normalized() + Vector3(0.001, 0, 0.001), Vector3.UP), hp)
	add_child(head)
	_light_spots.append({"pos": head.position + Vector3(0, -0.4, 0), "color": col, "energy": 9.0, "range": 22.0})


func _add_hologram(ring: PackedVector2Array, c: Vector2, top: float, mat: ShaderMaterial) -> void:
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	var w := _rng.randf_range(6.0, 11.0)
	qm.size = Vector2(w, w * 0.56)
	quad.mesh = qm
	var m := mat.duplicate() as ShaderMaterial
	m.set_shader_parameter("tint", NEON[_rng.randi() % NEON.size()])
	m.set_shader_parameter("seed", _rng.randf())
	quad.material_override = m
	var yaw := _rng.randf() * TAU
	quad.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(c.x, top + w * 0.35, c.y))
	add_child(quad)
	_light_spots.append({"pos": Vector3(c.x, top + 1.0, c.y), "color": m.get_shader_parameter("tint"), "energy": 4.0})


func _add_corner_tube(ring: PackedVector2Array, base: float, h: float) -> void:
	var v := ring[_rng.randi() % ring.size()]
	var tube := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.12, h - 3.5, 0.12)
	tube.mesh = bm
	var m := StandardMaterial3D.new()
	var col: Color = NEON[_rng.randi() % NEON.size()]
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col * 3.0
	tube.material_override = m
	tube.position = Vector3(v.x, base + 3.5 + (h - 3.5) * 0.5, v.y)
	add_child(tube)


## Real lights only for the signs nearest the camera; every sign still glows through bloom.
func _place_lights(near: Vector3) -> void:
	_light_spots.sort_custom(func(p: Dictionary, q: Dictionary) -> bool:
		return (p.pos as Vector3).distance_squared_to(near) < (q.pos as Vector3).distance_squared_to(near))
	for i in mini(max_lights, _light_spots.size()):
		var s: Dictionary = _light_spots[i]
		var l := OmniLight3D.new()
		l.position = s.pos
		l.light_color = s.color
		l.set_meta("base", float(s.energy))
		l.set_meta("lamp", bool(s.get("lamp", false)))
		l.omni_range = float(s.get("range", 9.0))
		l.omni_attenuation = 1.4
		l.light_volumetric_fog_energy = 2.5
		l.shadow_enabled = false
		add_child(l)
		_lights.append(l)
	_on_time(Atmosphere.clock_hour, Atmosphere.night_amount)
	if not Events.time_changed.is_connected(_on_time):
		Events.time_changed.connect(_on_time)


## Street lamps switch off by day; signs and shop lights stay on, dimmer (cyberpunk by daylight too).
func _on_time(_hour: float, night: float) -> void:
	StreetKit.set_lamps(night)
	for l in _lights:
		var e: float = l.get_meta("base") * (night if l.get_meta("lamp") else lerpf(0.35, 1.0, night))
		l.light_energy = e
		# A blackout hides a light; leave that to run out.
		if not l.has_meta("dark"):
			l.visible = e > 0.05


## Sagging bundles of power and cable-TV wires from pole to pole, the signature of an Indian street.
func _string_wires() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 0
	for i in _pole_tops.size():
		var a := _pole_tops[i]
		var best := -1
		var best_d := 48.0
		for j in _pole_tops.size():
			if j == i:
				continue
			var d := a.distance_to(_pole_tops[j])
			if d > 8.0 and d < best_d:
				best_d = d
				best = j
		if best < 0:
			continue
		var b := _pole_tops[best]
		for k in _rng.randi_range(2, 4):
			var off := Vector3(0, -k * 0.22, 0)
			_catenary(st, a + off, b + off, best_d * (0.035 + 0.02 * k))
			count += 1
	if count == 0:
		return
	var mi := MeshInstance3D.new()
	mi.name = "Wires"
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.02, 0.02, 0.02)
	m.roughness = 0.35
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _catenary(st: SurfaceTool, a: Vector3, b: Vector3, sag: float) -> void:
	const SEG := 10
	const R := 0.018
	var prev := a
	for s in range(1, SEG + 1):
		var t := float(s) / SEG
		var p := a.lerp(b, t) + Vector3(0, -sag * 4.0 * t * (1.0 - t), 0)
		var dir := (p - prev).normalized()
		var side := dir.cross(Vector3.UP).normalized() * R
		var up := side.cross(dir).normalized() * R
		for q: Array in [[side, up], [up, -side], [-side, -up], [-up, side]]:
			var o1: Vector3 = q[0]
			var o2: Vector3 = q[1]
			var nrm := (o1 + o2).normalized()
			for v: Vector3 in [prev + o1, p + o1, p + o2, prev + o1, p + o2, prev + o2]:
				st.set_normal(nrm)
				st.add_vertex(v)
		prev = p


## Lumo's blackout: lights within `radius` of `at` go dark for `seconds`, then flicker back. Returns how many.
func blackout(at: Vector3, radius: float, seconds: float) -> int:
	var hit: Array[OmniLight3D] = []
	for l in _lights:
		if l.visible and l.global_position.distance_to(at) < radius:
			l.visible = false
			l.set_meta("dark", true)
			hit.append(l)
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		for l in hit:
			if is_instance_valid(l):
				l.remove_meta("dark")
				l.visible = l.light_energy > 0.05)
	return hit.size()
