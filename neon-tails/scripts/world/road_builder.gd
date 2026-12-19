class_name RoadBuilder
extends Node3D
## Streets from OpenStreetMap (roads.json): tarmac carriageways with lane markings, raised footpaths and the
## black-and-yellow painted kerbs of Indian city roads. Traffic keeps left.

const KERB_H := 0.15
const MAJOR := ["trunk", "primary", "secondary", "trunk_link", "primary_link", "secondary_link"]

var roads: Array = []
## Centre lines of drivable roads, for traffic, lamp and pole placement: [{points, width, kind, name}]
var lanes: Array[Dictionary] = []


func build(city: CityBuilder) -> void:
	var path := city.slice_dir + "/roads.json"
	if not FileAccess.file_exists(path):
		return
	roads = (JSON.parse_string(FileAccess.get_file_as_string(path)) as Dictionary).roads
	var road_st := SurfaceTool.new()
	road_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var walk_st := SurfaceTool.new()
	walk_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col_faces := PackedVector3Array()
	for r: Dictionary in roads:
		var flat: Array = r.p
		var pts := PackedVector2Array()
		for i in range(0, flat.size(), 2):
			pts.append(Vector2(flat[i], flat[i + 1]))
		if pts.size() < 2:
			continue
		var w := float(r.width)
		var kind: String = r.kind
		var prio := 0.06 + (0.03 if kind in MAJOR else 0.0) + (0.015 if r.drivable else 0.0)
		if bool(r.drivable):
			_ribbon(road_st, city, pts, -w * 0.5, w * 0.5, prio, Color(float(r.lanes) / 8.0, 1.0 if r.oneway else 0.0, 1.0 if kind in MAJOR else 0.0), col_faces)
			lanes.append({"points": pts, "width": w, "kind": kind, "name": r.get("name", ""), "footpath": float(r.footpath), "major": kind in MAJOR})
			var foot := float(r.footpath)
			if foot > 0.0:
				for side: float in [-1.0, 1.0]:
					var inner := side * w * 0.5
					var outer := side * (w * 0.5 + foot)
					_ribbon(walk_st, city, pts, minf(inner, outer), maxf(inner, outer), prio + KERB_H, Color(0, 0, 0), col_faces)
					_kerb(walk_st, city, pts, inner, prio, side)
		else:
			_ribbon(walk_st, city, pts, -w * 0.5, w * 0.5, prio + 0.02, Color(0, 0, 0), col_faces)

	var road_mat := ShaderMaterial.new()
	road_mat.shader = load("res://shaders/road.gdshader")
	var m := "res://assets/materials/"
	road_mat.set_shader_parameter("asphalt_albedo", load(m + "asphalt_02/albedo.jpg"))
	road_mat.set_shader_parameter("asphalt_normal", load(m + "asphalt_02/normal.jpg"))
	road_mat.set_shader_parameter("asphalt_rough", load(m + "asphalt_02/rough.jpg"))
	var walk_mat := ShaderMaterial.new()
	walk_mat.shader = load("res://shaders/footpath.gdshader")
	walk_mat.set_shader_parameter("paving_albedo", load(m + "concrete_floor_worn_001/albedo.jpg"))
	walk_mat.set_shader_parameter("paving_normal", load(m + "concrete_floor_worn_001/normal.jpg"))
	for pair: Array in [[road_st, road_mat, "Roads"], [walk_st, walk_mat, "Footpaths"]]:
		var st: SurfaceTool = pair[0]
		st.generate_tangents()
		var mi := MeshInstance3D.new()
		mi.name = pair[2]
		mi.mesh = st.commit()
		mi.material_override = pair[1]
		add_child(mi)
	var body := StaticBody3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(col_faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


## A strip offset `a`..`b` metres sideways from the centre line, draped on the terrain every few metres.
## UV.x = 0..1 across the strip, UV.y = metres along it. COLOR carries lane data for the shader.
func _ribbon(st: SurfaceTool, city: CityBuilder, pts: PackedVector2Array, a: float, b: float, lift: float,
		color: Color, col: PackedVector3Array) -> void:
	var dense := _densify(pts, 4.0)
	var run := 0.0
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	for i in dense.size():
		var p := dense[i]
		var t := _tangent(dense, i)
		var n := Vector2(-t.y, t.x)
		var pl := p + n * a
		var pr := p + n * b
		var vl := Vector3(pl.x, city.ground_height(pl.x, pl.y) + lift, pl.y)
		var vr := Vector3(pr.x, city.ground_height(pr.x, pr.y) + lift, pr.y)
		if i > 0:
			run += dense[i].distance_to(dense[i - 1])
			var r0 := run - dense[i].distance_to(dense[i - 1])
			var quad := [[prev_l, Vector2(0, r0)], [vl, Vector2(0, run)], [vr, Vector2(1, run)],
				[prev_l, Vector2(0, r0)], [vr, Vector2(1, run)], [prev_r, Vector2(1, r0)]]
			# Wind so the face points up whichever way the strip runs.
			var up := (vl - prev_l).cross(prev_r - prev_l).y > 0.0
			if not up:
				quad = [quad[0], quad[2], quad[1], quad[3], quad[5], quad[4]]
			for q: Array in quad:
				st.set_color(color)
				st.set_normal(Vector3.UP)
				st.set_uv(q[1])
				st.add_vertex(q[0])
				col.append(q[0])
		prev_l = vl
		prev_r = vr


## The vertical face of the kerb, painted in alternating black and yellow blocks (UV.x = 2 marks a kerb).
func _kerb(st: SurfaceTool, city: CityBuilder, pts: PackedVector2Array, off: float, lift: float, side: float) -> void:
	var dense := _densify(pts, 4.0)
	var run := 0.0
	for i in range(1, dense.size()):
		var t0 := _tangent(dense, i - 1)
		var t1 := _tangent(dense, i)
		var p0 := dense[i - 1] + Vector2(-t0.y, t0.x) * off
		var p1 := dense[i] + Vector2(-t1.y, t1.x) * off
		var g0 := city.ground_height(p0.x, p0.y) + lift
		var g1 := city.ground_height(p1.x, p1.y) + lift
		var seg := p0.distance_to(p1)
		var nrm := Vector3(-t1.y, 0, t1.x) * -side
		var v := [Vector3(p0.x, g0, p0.y), Vector3(p0.x, g0 + KERB_H, p0.y), Vector3(p1.x, g1 + KERB_H, p1.y), Vector3(p1.x, g1, p1.y)]
		var uv := [Vector2(2, run), Vector2(3, run), Vector2(3, run + seg), Vector2(2, run + seg)]
		var order := [0, 1, 2, 0, 2, 3] if side > 0.0 else [0, 2, 1, 0, 3, 2]
		for k: int in order:
			st.set_color(Color(0, 0, 0))
			st.set_normal(nrm)
			st.set_uv(uv[k])
			st.add_vertex(v[k])
		run += seg


func _densify(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array([pts[0]])
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var b := pts[i]
		var n := maxi(1, int(a.distance_to(b) / step))
		for k in range(1, n + 1):
			out.append(a.lerp(b, float(k) / n))
	return out


func _tangent(pts: PackedVector2Array, i: int) -> Vector2:
	var a := pts[maxi(0, i - 1)]
	var b := pts[mini(pts.size() - 1, i + 1)]
	var t := (b - a)
	return t.normalized() if t.length() > 0.001 else Vector2.RIGHT
