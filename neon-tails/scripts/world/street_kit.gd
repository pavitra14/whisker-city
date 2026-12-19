class_name StreetKit
extends Node3D
## Real scanned objects along the real streets: electricity poles with their crossarms, transformers and
## sagging wire bundles, lamps on the poles, rolling shutters on shopfronts, parked cars under covers, and
## the footpath clutter of an Indian market (plastic chairs, crates, gas cylinders, rubbish bags, boxes,
## plants, old tyres). Every repeated thing is a MultiMesh. Models: Poly Haven, CC0.

const P := "res://assets/props/"
const CELL := 2.0
const POLE_SCALE := 1.45
const POLE_EVERY := 34.0

## Lamp lens materials, brightened and dimmed by the clock.
static var lamp_lenses: Array[StandardMaterial3D] = []

var _night_shutters: Node3D
var city: CityBuilder
var roads: RoadBuilder
var light_spots: Array[Dictionary] = []

var _rng := RandomNumberGenerator.new()
var _edge := PackedFloat32Array() ## per cell: metres from the nearest carriageway edge (negative = on it)
var _solid := PackedByteArray() ## per cell: 1 where a building stands
var _major := PackedByteArray() ## per cell: 1 if the nearest road is a main road
var _gw := 0
var _gd := 0
var _go := Vector2.ZERO
var _poles: Array[Transform3D] = []
var _bodies: StaticBody3D


## First step: the street and building grids (needs footprints, not building meshes).
func prepare(c: CityBuilder, r: RoadBuilder) -> void:
	city = c
	roads = r
	_rng.seed = 4719
	_make_grids()


func build() -> void:
	_bodies = StaticBody3D.new()
	_bodies.name = "PropColliders"
	add_child(_bodies)
	var t0 := Time.get_ticks_msec()
	_poles_and_wires()
	_footpath_clutter()
	_parked_cars()
	_shopfronts()
	print("StreetKit: %d poles, %d lights in %d ms" % [_poles.size(), light_spots.size(), Time.get_ticks_msec() - t0])


## Distance from the nearest road edge, for anything that wants to know whether it faces a street.
func edge_dist(x: float, z: float) -> float:
	var i := _cell(x, z)
	return 99.0 if i < 0 else _edge[i]


func solid_at(x: float, z: float) -> bool:
	var i := _cell(x, z)
	return i >= 0 and _solid[i] == 1


## A wall from a to b with outward normal n is a street front if the street is within a few metres.
func street_facing(a: Vector2, b: Vector2, n: Vector2) -> bool:
	var m := (a + b) * 0.5 + n * 2.0
	return not solid_at(m.x, m.y) and edge_dist(m.x, m.y) < 4.5


## 0: not on a street, 1: a side street, 2: a main road (more of its walls are shopfronts).
func street_class(a: Vector2, b: Vector2, n: Vector2) -> int:
	if not street_facing(a, b, n):
		return 0
	var m := (a + b) * 0.5 + n * 2.0
	var i := _cell(m.x, m.y)
	return 2 if i >= 0 and _major[i] == 1 else 1


## Whether a street wall has shops on its ground floor (else it is a house front). Mirrored in facade.gdshader.
static func shop_wall(key: int, cls: int) -> bool:
	return cls > 0 and pcg(key * 7 + 3) % 100 < (85 if cls == 2 else 35)


func _cell(x: float, z: float) -> int:
	var ix := int((x - _go.x) / CELL)
	var iz := int((z - _go.y) / CELL)
	if ix < 0 or iz < 0 or ix >= _gw or iz >= _gd:
		return -1
	return iz * _gw + ix


func _make_grids() -> void:
	_go = city.terrain_origin
	_gw = int(ceil((city.terrain_w - 1) * city.terrain_spacing / CELL))
	_gd = int(ceil((city.terrain_d - 1) * city.terrain_spacing / CELL))
	_edge.resize(_gw * _gd)
	_edge.fill(99.0)
	_solid.resize(_gw * _gd)
	_solid.fill(0)
	_major.resize(_gw * _gd)
	_major.fill(0)
	for lane: Dictionary in roads.lanes:
		var half := float(lane.width) * 0.5
		var maj := 1 if (lane.major or lane.kind == "tertiary") else 0
		var reach := half + 8.0
		var cells := int(ceil(reach / CELL))
		for p: Vector2 in roads._densify(lane.points, 3.0):
			var cx := int((p.x - _go.x) / CELL)
			var cz := int((p.y - _go.y) / CELL)
			for dz in range(-cells, cells + 1):
				var iz := cz + dz
				if iz < 0 or iz >= _gd:
					continue
				for dx in range(-cells, cells + 1):
					var ix := cx + dx
					if ix < 0 or ix >= _gw:
						continue
					var q := _go + Vector2((ix + 0.5) * CELL, (iz + 0.5) * CELL)
					var d := q.distance_to(p) - half
					var k := iz * _gw + ix
					if d < _edge[k]:
						_edge[k] = d
						_major[k] = maj
	for ring: PackedVector2Array in city.footprints:
		var bb := Rect2(ring[0], Vector2.ZERO)
		for v in ring:
			bb = bb.expand(v)
		var x0 := int((bb.position.x - _go.x) / CELL)
		var z0 := int((bb.position.y - _go.y) / CELL)
		var x1 := int((bb.end.x - _go.x) / CELL)
		var z1 := int((bb.end.y - _go.y) / CELL)
		for iz in range(maxi(z0, 0), mini(z1 + 1, _gd)):
			for ix in range(maxi(x0, 0), mini(x1 + 1, _gw)):
				var q := _go + Vector2((ix + 0.5) * CELL, (iz + 0.5) * CELL)
				if Geometry2D.is_point_in_polygon(q, ring):
					_solid[iz * _gw + ix] = 1


## Walks a lane's centre line, calling fn(point, tangent, normal) every `step` metres from `start`.
func _walk(lane: Dictionary, step: float, start: float, fn: Callable) -> void:
	var dense: PackedVector2Array = roads._densify(lane.points, 1.0)
	var next := start
	var run := 0.0
	for i in range(1, dense.size()):
		run += dense[i].distance_to(dense[i - 1])
		if run >= next:
			var t := roads._tangent(dense, i)
			fn.call(dense[i], t, Vector2(-t.y, t.x))
			next += step


func _ground_xf(p: Vector2, x_axis: Vector3, lift := 0.0) -> Transform3D:
	var z_axis := x_axis.cross(Vector3.UP).normalized()
	return Transform3D(Basis(x_axis.normalized(), Vector3.UP, z_axis), Vector3(p.x, city.ground_height(p.x, p.y) + lift, p.y))


## Concrete-and-steel distribution poles every ~34 m along one side of each road, crossarm across the
## road, a lamp arm toward the carriageway, and 3-6 sagging wires to the next pole on the same road.
func _poles_and_wires() -> void:
	var pole_parts := ModelLib.parts(P + "modular_electricity_poles/modular_electricity_poles_1k.gltf",
		PackedStringArray(["preset_01_*"]), Vector3(-2.57, 0, -0.07), POLE_SCALE)
	var heads: Array[Transform3D] = []
	var arms: Array[Transform3D] = []
	var wires := SurfaceTool.new()
	wires.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lane_i := 0
	for lane: Dictionary in roads.lanes:
		lane_i += 1
		var half := float(lane.width) * 0.5
		var foot := float(lane.footpath)
		var side := 1.0 if lane_i % 2 == 0 else -1.0
		var off := half + (clampf(foot * 0.35, 0.3, 0.9) if foot > 0.0 else 0.7)
		var sodium := _rng.randf() < 0.5
		var tops: Array[Transform3D] = []
		_walk(lane, POLE_EVERY, _rng.randf_range(4.0, 20.0), func(p: Vector2, t: Vector2, n: Vector2) -> void:
			var at := p + n * side * off
			if solid_at(at.x, at.y):
				return
			var across := Vector3(n.x, 0, n.y) * side
			var xf := _ground_xf(at, across).rotated_local(Vector3.UP, _rng.randf_range(-0.06, 0.06))
			_poles.append(xf)
			tops.append(xf)
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = 0.14
			cyl.height = 8.0
			cs.shape = cyl
			cs.position = xf.origin + Vector3(0, 4.0, 0)
			_bodies.add_child(cs)
			# Lamp: an arm reaching 1.6 m over the road at 7.2 m, LED or old sodium.
			var toward := -across
			var arm_base := xf.origin + Vector3(0, 7.0, 0)
			arms.append(Transform3D(Basis(toward, Vector3.UP, toward.cross(Vector3.UP)), arm_base + toward * 0.8))
			var head_at := arm_base + toward * 1.65 + Vector3(0, 0.12, 0)
			heads.append(Transform3D(Basis.looking_at(toward, Vector3.UP), head_at))
			var col := Color(1.0, 0.52, 0.16) if sodium else Color(0.86, 0.93, 1.0)
			light_spots.append({"pos": head_at - Vector3(0, 0.5, 0), "color": col, "energy": 7.0 if sodium else 8.0, "range": 20.0, "lamp": true}))
		for k in range(1, tops.size()):
			var a := tops[k - 1]
			var b := tops[k]
			var span := a.origin.distance_to(b.origin)
			if span > POLE_EVERY * 1.8:
				continue
			for w in [-0.85, -0.3, 0.3, 0.85]:
				var y := 7.95
				_catenary(wires, a * Vector3(w * POLE_SCALE * 0.75, y, 0), b * Vector3(w * POLE_SCALE * 0.75, y, 0), span * 0.022, 0.011)
			for w in _rng.randi_range(1, 3):
				var y2 := 5.6 - w * 0.18
				_catenary(wires, a.origin + Vector3(0, y2, 0), b.origin + Vector3(0, y2, 0), span * (0.04 + 0.015 * w), 0.016)
	ModelLib.scatter(self, "Poles", pole_parts, _poles, 450.0)
	ModelLib.scatter(self, "LampArms", [{"mesh": _arm_mesh(), "xform": Transform3D()}], arms, 350.0)
	ModelLib.scatter(self, "LampHeads", [{"mesh": _head_mesh(), "xform": Transform3D()}], heads, 500.0, false)
	var mi := MeshInstance3D.new()
	mi.name = "Wires"
	mi.mesh = wires.commit()
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.03, 0.03, 0.03)
	m.roughness = 0.4
	m.metallic = 0.3
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mi)


func _arm_mesh() -> Mesh:
	var cm := CylinderMesh.new()
	cm.top_radius = 0.035
	cm.bottom_radius = 0.035
	cm.height = 1.75
	cm.radial_segments = 8
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.3, 0.31, 0.3)
	m.metallic = 0.8
	m.roughness = 0.5
	cm.material = m
	# Lie the cylinder along its local X axis.
	var st := SurfaceTool.new()
	st.create_from(cm, 0)
	var arr := st.commit_to_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var rot := Basis(Vector3.BACK, PI * 0.5)
	for i in verts.size():
		verts[i] = rot * verts[i]
		norms[i] = rot * norms[i]
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	out.surface_set_material(0, m)
	return out


## A flat LED street-light head: dark housing, a glowing lens on its underside.
func _head_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var housing := BoxMesh.new()
	housing.size = Vector3(0.32, 0.1, 0.62)
	st.append_from(housing, 0, Transform3D())
	var body := st.commit()
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(0.16, 0.17, 0.18)
	hm.metallic = 0.6
	hm.roughness = 0.4
	body.surface_set_material(0, hm)
	var lens := BoxMesh.new()
	lens.size = Vector3(0.26, 0.02, 0.5)
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(0.1, 0.1, 0.1)
	lm.emission_enabled = true
	lm.emission = Color(1.0, 0.85, 0.65)
	lm.emission_energy_multiplier = 8.0 * Atmosphere.night_amount
	lamp_lenses.append(lm)
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	st2.append_from(lens, 0, Transform3D(Basis(), Vector3(0, -0.055, 0)))
	st2.set_material(lm)
	st2.commit(body)
	body.surface_set_material(1, lm)
	return body


static func _catenary(st: SurfaceTool, a: Vector3, b: Vector3, sag: float, r: float) -> void:
	const SEG := 12
	var prev := a
	for s in range(1, SEG + 1):
		var t := float(s) / SEG
		var p := a.lerp(b, t) + Vector3(0, -sag * 4.0 * t * (1.0 - t), 0)
		var dir := (p - prev).normalized()
		var side := dir.cross(Vector3.UP).normalized() * r
		var up := side.cross(dir).normalized() * r
		for q: Array in [[side, up], [up, -side], [-side, -up], [-up, side]]:
			var o1: Vector3 = q[0]
			var o2: Vector3 = q[1]
			var nrm := (o1 + o2).normalized()
			for v: Vector3 in [prev + o1, p + o1, p + o2, prev + o1, p + o2, prev + o2]:
				st.set_normal(nrm)
				st.add_vertex(v)
		prev = p


## Market clutter on the building side of each footpath.
func _footpath_clutter() -> void:
	var kinds := {
		"chair": ModelLib.parts(P + "plastic_monobloc_chair_01/plastic_monobloc_chair_01_1k.gltf"),
		"crate": ModelLib.parts(P + "plastic_crate_01/plastic_crate_01_1k.gltf"),
		"lpg": ModelLib.parts(P + "small_lpg_tank/small_lpg_tank_1k.gltf"),
		"bag": ModelLib.parts(P + "trashbag/trashbag_1k.gltf"),
		"box": ModelLib.parts(P + "cardboard_box_01/cardboard_box_01_1k.gltf"),
		"plant": ModelLib.parts(P + "potted_plant_02/potted_plant_02_1k.gltf"),
		"tyre": ModelLib.parts(P + "old_tyre/old_tyre_1k.gltf", PackedStringArray(), Vector3(0, -0.3, 0)),
		"bin": ModelLib.parts(P + "metal_trash_can/metal_trash_can_1k.gltf", PackedStringArray(["metal_trash_can_rust*"]), Vector3(-0.5, 0, 0)),
		"wbox": ModelLib.parts(P + "wooden_crate_01/wooden_crate_01_1k.gltf"),
		"ubox": ModelLib.parts(P + "utility_box_01/utility_box_01_1k.gltf"),
	}
	var places := {}
	for k: String in kinds:
		var arr: Array[Transform3D] = []
		places[k] = arr
	for lane: Dictionary in roads.lanes:
		var half := float(lane.width) * 0.5
		var foot := float(lane.footpath)
		for side: float in [-1.0, 1.0]:
			_walk(lane, 3.5, _rng.randf() * 3.0, func(p: Vector2, t: Vector2, n: Vector2) -> void:
				if _rng.randf() > 0.3:
					return
				var depth := half + maxf(foot, 1.0) + _rng.randf_range(-0.2, 0.6)
				var at := p + n * side * depth
				if solid_at(at.x, at.y):
					at = p + n * side * (half + maxf(foot, 1.0) * 0.6)
					if solid_at(at.x, at.y):
						return
				var face := Vector3(-n.x, 0, -n.y) * side
				var along := Vector3(t.x, 0, t.y)
				var lift := KERB_LIFT if foot > 0.0 else 0.04
				var roll := _rng.randf()
				if roll < 0.18:
					for c in _rng.randi_range(1, 3):
						var q := at + t * (c * 0.75) + n * side * _rng.randf_range(-0.2, 0.2)
						(places.chair as Array[Transform3D]).append(_ground_xf(q, along.rotated(Vector3.UP, _rng.randf_range(-0.8, 0.8)), lift))
				elif roll < 0.32:
					var stack := _rng.randi_range(1, 4)
					for c in stack:
						(places.crate as Array[Transform3D]).append(_ground_xf(at, along.rotated(Vector3.UP, _rng.randf_range(-0.1, 0.1)), lift + c * 0.26))
					if _rng.randf() < 0.5:
						(places.crate as Array[Transform3D]).append(_ground_xf(at + t * 0.45, along, lift))
				elif roll < 0.42:
					for c in _rng.randi_range(1, 3):
						(places.lpg as Array[Transform3D]).append(_ground_xf(at + t * (c * 0.45), along.rotated(Vector3.UP, _rng.randf() * TAU), lift))
				elif roll < 0.58:
					for c in _rng.randi_range(2, 6):
						var q := at + t * _rng.randf_range(-0.8, 0.8) + n * side * _rng.randf_range(-0.3, 0.3)
						var s := _rng.randf_range(0.8, 1.15)
						(places.bag as Array[Transform3D]).append(_ground_xf(q, along.rotated(Vector3.UP, _rng.randf() * TAU), lift).scaled_local(Vector3.ONE * s))
				elif roll < 0.7:
					for c in _rng.randi_range(1, 4):
						var q := at + t * _rng.randf_range(-0.5, 0.5)
						(places.box as Array[Transform3D]).append(_ground_xf(q, along.rotated(Vector3.UP, _rng.randf_range(-0.4, 0.4)), lift + (c / 2) * 0.33))
				elif roll < 0.8:
					for c in _rng.randi_range(1, 3):
						(places.plant as Array[Transform3D]).append(_ground_xf(at + t * (c * 0.6), along.rotated(Vector3.UP, _rng.randf() * TAU), lift))
				elif roll < 0.86:
					(places.tyre as Array[Transform3D]).append(_ground_xf(at, face, lift).rotated_local(Vector3.RIGHT, -0.2))
				elif roll < 0.92:
					(places.bin as Array[Transform3D]).append(_ground_xf(at, along.rotated(Vector3.UP, _rng.randf_range(-0.5, 0.5)), lift))
				elif roll < 0.97:
					(places.wbox as Array[Transform3D]).append(_ground_xf(at, along, lift))
				else:
					(places.ubox as Array[Transform3D]).append(_ground_xf(at, face.cross(Vector3.UP), lift)))
	for k: String in kinds:
		ModelLib.scatter(self, "Clutter_" + k, kinds[k], places[k], 140.0)


const KERB_LIFT := RoadBuilder.KERB_H + 0.08
## Shopfront bays: the facade shader lays out the same bays on street walls and uses the same hash, so a
## 3D shutter stands exactly where the shader leaves a closed bay, and open bays show a lit shop inside.
const BAY_M := 2.9


static func pcg(v: int) -> int:
	var state := (v * 747796405 + 2891336453) & 0xFFFFFFFF
	var word := (((state >> ((state >> 28) + 4)) ^ state) * 277803737) & 0xFFFFFFFF
	return ((word >> 22) ^ word) & 0xFFFFFFFF


## A quarter of shops stay shuttered all day (closed down, holiday, godown); at night most close.
const CLOSED_DAY := 250
const CLOSED_NIGHT := 750


static func bay_closed(key: int, bay: int, at_night := true) -> bool:
	return pcg(key * 32 + bay) % 1000 < (CLOSED_NIGHT if at_night else CLOSED_DAY)


## Cars parked under dust covers along side streets.
func _parked_cars() -> void:
	var car := ModelLib.parts(P + "covered_car/covered_car_1k.gltf", PackedStringArray(), Vector3(0.05, 0, 0.02))
	var places: Array[Transform3D] = []
	for lane: Dictionary in roads.lanes:
		if lane.major or float(lane.width) < 5.0:
			continue
		var half := float(lane.width) * 0.5
		_walk(lane, 26.0, _rng.randf_range(5.0, 20.0), func(p: Vector2, t: Vector2, n: Vector2) -> void:
			if _rng.randf() > 0.45:
				return
			var side := -1.0 if _rng.randf() < 0.5 else 1.0
			var at := p + n * side * (half - 1.05)
			if solid_at(at.x, at.y):
				return
			var along := Vector3(n.x, 0, n.y)
			var xf := _ground_xf(at, along, 0.08).rotated_local(Vector3.UP, _rng.randf_range(-0.05, 0.05))
			places.append(xf)
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(1.75, 1.35, 4.3)
			cs.shape = box
			cs.transform = Transform3D(xf.basis, xf * Vector3(0, 0.7, 0))
			_bodies.add_child(cs))
	ModelLib.scatter(self, "ParkedCars", car, places, 300.0)


## Rolling steel shutters on street-facing ground floors (most shops close at night), and split-AC units.
func _shopfronts() -> void:
	var plain := ModelLib.parts(P + "rollershutter_door/rollershutter_door_1k.gltf", PackedStringArray(["rollershutter_door"]))
	var tagged := ModelLib.parts(P + "rollershutter_door/rollershutter_door_1k.gltf", PackedStringArray(["rollershutter_door_graffiti"]), Vector3(2.0, 0, 0))
	# Two sets: shutters that stay down all day, and those pulled down only at night.
	var groups := [_shutter_group(), _shutter_group()]
	const PAINT := [Color(0.62, 0.62, 0.6), Color(0.42, 0.5, 0.62), Color(0.42, 0.56, 0.46), Color(0.6, 0.38, 0.33),
		Color(0.5, 0.5, 0.48), Color(0.66, 0.6, 0.45)]
	for i in city.footprints.size():
		var ring: PackedVector2Array = city.footprints[i]
		var base := city.bases[i]
		var c := Vector2.ZERO
		for v in ring:
			c += v
		c /= ring.size()
		for e in ring.size():
			var a := ring[e]
			var b := ring[(e + 1) % ring.size()]
			var len := a.distance_to(b)
			if len < 2.8:
				continue
			var n := Vector2((b - a).y, -(b - a).x).normalized()
			if n.dot((a + b) * 0.5 - c) < 0.0:
				n = -n
			var key := i * 64 + mini(e, 63)
			if not shop_wall(key, street_class(a, b, n)):
				continue
			var bays := int((len - 0.6) / BAY_M)
			var dir := (b - a) / len
			var x_axis := Vector3(dir.x, 0, dir.y)
			var z_axis := Vector3(n.x, 0, n.y)
			if x_axis.cross(Vector3.UP).dot(z_axis) < 0.0:
				x_axis = -x_axis
			for k in bays:
				if not bay_closed(key, k):
					continue
				var grp: Dictionary = groups[0 if bay_closed(key, k, false) else 1]
				var t := (len - bays * BAY_M) * 0.5 + (k + 0.5) * BAY_M
				var at := a + dir * t + n * 0.03
				var g := maxf(base, city.ground_height(at.x, at.y)) - 0.05
				var xf := Transform3D(Basis(x_axis, Vector3.UP, z_axis).scaled_local(Vector3(2.35, 1.17, 1.0)), Vector3(at.x, g, at.y))
				if pcg(key * 32 + k + 7) % 100 < 12:
					(grp.tag as Array[Transform3D]).append(xf)
				else:
					(grp.by_paint[pcg(key + 3) % PAINT.size()] as Array[Transform3D]).append(xf)
	for gi in 2:
		var holder := Node3D.new()
		holder.name = "ShuttersAllDay" if gi == 0 else "ShuttersAtNight"
		add_child(holder)
		var grp: Dictionary = groups[gi]
		for c in PAINT.size():
			ModelLib.scatter(holder, "Shutters%d" % c, plain, grp.by_paint[c], 260.0, true, PAINT[c] * 1.5)
		ModelLib.scatter(holder, "ShuttersTagged", tagged, grp.tag, 260.0)
		if gi == 1:
			_night_shutters = holder
	_night_shutters.visible = Atmosphere.night_amount > 0.5
	Events.time_changed.connect(func(_h: float, night: float) -> void:
		_night_shutters.visible = night > 0.5)


func _shutter_group() -> Dictionary:
	var by_paint: Array = []
	for c in 6:
		var arr: Array[Transform3D] = []
		by_paint.append(arr)
	var tag: Array[Transform3D] = []
	return {"by_paint": by_paint, "tag": tag}


## Street lamp heads glow at night and go dark by day.
static func set_lamps(night: float) -> void:
	for m in lamp_lenses:
		m.emission_energy_multiplier = 8.0 * night
