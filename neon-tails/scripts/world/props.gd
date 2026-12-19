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
					var along := a.lerp(b, _rng.randf_range(0.15, 0.85)) + n * 0.25
					acs.append(Transform3D(Basis(Vector3.UP, yaw), Vector3(along.x, base + f * CityBuilder.STOREY_M + 1.0, along.y)))
	add_child(_multimesh("WaterTanks", _tank_mesh(), tanks))
	add_child(_multimesh("WindowACs", _ac_mesh(), acs))
	add_child(_multimesh("Dishes", _dish_mesh(), dishes))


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
