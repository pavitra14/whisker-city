class_name RoofProps
extends Node3D
## The clutter that makes an Indian roofline: black plastic water tanks on stands, window AC units, dish
## antennas. Everything repeated is a MultiMesh, so thousands of props cost a handful of draw calls.

var _rng := RandomNumberGenerator.new()


func populate(city: CityBuilder) -> void:
	_rng.seed = 23
	var tanks: Array[Transform3D] = []
	var acs: Array[Transform3D] = []
	var dishes: Array[Transform3D] = []
	var acs_rust: Array[Transform3D] = []
	var stair := SurfaceTool.new()
	stair.begin(Mesh.PRIMITIVE_TRIANGLES)
	var doors := SurfaceTool.new()
	doors.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in city.footprints.size():
		var ring: PackedVector2Array = city.footprints[i]
		var h := city.heights[i]
		var base := city.bases[i]
		var roof_y := base + h - (CityBuilder.PARAPET_M if h > 4.5 else 0.0)
		var bb := Rect2(ring[0], Vector2.ZERO)
		for v in ring:
			bb = bb.expand(v)
		if bb.get_area() < 20.0:
			continue
		# 1-3 water tanks per roof, on a short stand.
		for t in _rng.randi_range(1, 3):
			var p := _random_inside(ring, bb)
			if p == Vector2.INF:
				continue
			var s := _rng.randf_range(0.85, 1.25)
			tanks.append(Transform3D(Basis.from_scale(Vector3(s, s, s)).rotated(Vector3.UP, _rng.randf() * TAU),
				Vector3(p.x, roof_y + 0.6 + 0.6 * s, p.y)))
		# The stair tower ("mumty") that gives a flat roof its door, on most buildings of two floors or more.
		if h > 5.5 and bb.get_area() > 70.0 and _rng.randf() < 0.75:
			_mumty(stair, doors, ring, roof_y)
		if _rng.randf() < 0.3:
			var p := _random_inside(ring, bb)
			if p != Vector2.INF:
				dishes.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).rotated(Vector3.RIGHT, -0.5), Vector3(p.x, roof_y + 0.9, p.y)))
		# Window AC units hanging on upper floors.
		var floors := int(h / CityBuilder.STOREY_M)
		if floors >= 2:
			var c := Vector2.ZERO
			for v in ring:
				c += v
			c /= ring.size()
			for e in ring.size():
				var a := ring[e]
				var b := ring[(e + 1) % ring.size()]
				var len := a.distance_to(b)
				if len < 4.0 or _rng.randf() > 0.45:
					continue
				var n := Vector2((b - a).y, -(b - a).x).normalized()
				if n.dot((a + b) * 0.5 - c) < 0.0:
					n = -n
				var yaw := atan2(n.x, n.y)
				for k in _rng.randi_range(1, 3):
					var f := _rng.randi_range(1, floors - 1)
					var along := a.lerp(b, _rng.randf_range(0.15, 0.85)) + n * 0.06
					var xf := Transform3D(Basis(Vector3.UP, yaw), Vector3(along.x, base + f * CityBuilder.STOREY_M + _rng.randf_range(0.3, 1.6), along.y))
					(acs_rust if _rng.randf() < 0.4 else acs).append(xf)
	add_child(_multimesh("WaterTanks", _tank_mesh(), tanks))
	var ac_path := "res://assets/props/exterior_aircon_unit/exterior_aircon_unit_1k.gltf"
	ModelLib.scatter(self, "SplitACs", ModelLib.parts(ac_path, PackedStringArray(["exterior_aircon_unit"]), Vector3(-0.49, -0.32, -0.22)), acs, 160.0)
	ModelLib.scatter(self, "SplitACsRusted", ModelLib.parts(ac_path, PackedStringArray(["exterior_aircon_unit_rusted"]), Vector3(0.51, -0.32, -0.22)), acs_rust, 160.0)
	add_child(_multimesh("Dishes", _dish_mesh(), dishes))
	var wall := StandardMaterial3D.new()
	wall.albedo_texture = load("res://assets/materials/beige_wall_001/albedo.jpg")
	wall.normal_enabled = true
	wall.normal_texture = load("res://assets/materials/beige_wall_001/normal.jpg")
	wall.roughness_texture = load("res://assets/materials/beige_wall_001/rough.jpg")
	wall.uv1_triplanar = true
	wall.uv1_world_triplanar = true
	wall.uv1_scale = Vector3(0.4, 0.4, 0.4)
	wall.albedo_color = Color(0.82, 0.76, 0.7)
	var mi := MeshInstance3D.new()
	mi.name = "StairTowers"
	stair.generate_normals()
	mi.mesh = stair.commit()
	mi.material_override = wall
	add_child(mi)
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.18, 0.2, 0.22)
	dm.metallic = 0.6
	dm.roughness = 0.55
	var di := MeshInstance3D.new()
	di.name = "RoofDoors"
	doors.generate_normals()
	di.mesh = doors.commit()
	di.material_override = dm
	add_child(di)


## A 2.6 x 3.4 m box with a slab roof and a steel door, aligned to the building's longest wall.
func _mumty(st: SurfaceTool, doors: SurfaceTool, ring: PackedVector2Array, roof_y: float) -> void:
	var best := 0.0
	var dir := Vector2.RIGHT
	for e in ring.size():
		var d := ring[(e + 1) % ring.size()] - ring[e]
		if d.length() > best:
			best = d.length()
			dir = d.normalized()
	var nrm := Vector2(-dir.y, dir.x)
	var bb := Rect2(ring[0], Vector2.ZERO)
	for v in ring:
		bb = bb.expand(v)
	for attempt in 10:
		var p := _random_inside(ring, bb)
		if p == Vector2.INF:
			return
		var ok := true
		for corner: Vector2 in [Vector2(-1.6, -2.0), Vector2(1.6, -2.0), Vector2(1.6, 2.0), Vector2(-1.6, 2.0)]:
			if not Geometry2D.is_point_in_polygon(p + dir * corner.x + nrm * corner.y, ring):
				ok = false
		if not ok:
			continue
		var basis := Basis(Vector3(dir.x, 0, dir.y), Vector3.UP, Vector3(dir.x, 0, dir.y).cross(Vector3.UP))
		var h := _rng.randf_range(2.5, 2.8)
		var box := BoxMesh.new()
		box.size = Vector3(2.6, h, 3.4)
		st.append_from(box, 0, Transform3D(basis, Vector3(p.x, roof_y + h * 0.5, p.y)))
		var slab := BoxMesh.new()
		slab.size = Vector3(3.0, 0.14, 3.8)
		st.append_from(slab, 0, Transform3D(basis, Vector3(p.x, roof_y + h + 0.07, p.y)))
		var door := BoxMesh.new()
		door.size = Vector3(0.95, 2.05, 0.06)
		doors.append_from(door, 0, Transform3D(basis, Vector3(p.x, roof_y + 1.03, p.y) + basis.z * 1.71))
		return


func _random_inside(ring: PackedVector2Array, bb: Rect2) -> Vector2:
	for attempt in 8:
		var p := Vector2(_rng.randf_range(bb.position.x + 1.0, bb.end.x - 1.0), _rng.randf_range(bb.position.y + 1.0, bb.end.y - 1.0))
		if Geometry2D.is_point_in_polygon(p, ring):
			return p
	return Vector2.INF


func _multimesh(n: String, mesh: Mesh, xforms: Array[Transform3D]) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = n
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.multimesh = mm
	return mmi


func _tank_mesh() -> Mesh:
	# A ribbed black polyethylene tank, the kind on nearly every roof in the country.
	var cm := CylinderMesh.new()
	cm.top_radius = 0.5
	cm.bottom_radius = 0.56
	cm.height = 1.2
	cm.radial_segments = 20
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.03, 0.03, 0.035)
	m.roughness = 0.45
	m.clearcoat_enabled = true
	m.clearcoat = 0.4
	cm.material = m
	return cm


func _ac_mesh() -> Mesh:
	var bm := BoxMesh.new()
	bm.size = Vector3(0.75, 0.5, 0.42)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.72, 0.72, 0.68)
	m.roughness = 0.5
	m.metallic = 0.3
	bm.material = m
	return bm


func _dish_mesh() -> Mesh:
	var sm := SphereMesh.new()
	sm.radius = 0.45
	sm.height = 0.25
	sm.is_hemisphere = true
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.75, 0.75, 0.75)
	m.roughness = 0.4
	m.metallic = 0.6
	sm.material = m
	return sm
