class_name ModelLib
extends RefCounted
## Loads scanned glTF props (Poly Haven, CC0) and turns chosen parts of them into MultiMesh instances.
## A part list is [{mesh, xform}] in the model's own space; `pivot` moves the model so the part that
## stands on the ground sits at the origin.

static var _cache := {}


static func parts(path: String, include: PackedStringArray = PackedStringArray(), pivot := Vector3.ZERO, scale := 1.0) -> Array:
	var key := "%s|%s|%s|%s" % [path, ",".join(include), pivot, scale]
	if _cache.has(key):
		return _cache[key]
	var ps: PackedScene = load(path)
	var root := ps.instantiate()
	var out: Array = []
	_walk(root, Transform3D(), out, include)
	root.free()
	var fix := Transform3D(Basis.from_scale(Vector3.ONE * scale), -pivot * scale)
	for p: Dictionary in out:
		p.xform = fix * (p.xform as Transform3D)
	_cache[key] = out
	return out


static func _walk(n: Node, xf: Transform3D, out: Array, include: PackedStringArray) -> void:
	var t := xf
	if n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D:
		var ok := include.is_empty()
		for pre in include:
			if String(n.name) == pre or (pre.ends_with("*") and String(n.name).begins_with(pre.trim_suffix("*"))):
				ok = true
		if ok:
			out.append({"mesh": (n as MeshInstance3D).mesh, "xform": t})
	for c in n.get_children():
		_walk(c, t, out, include)


## Bakes a part list into one mesh with one surface per material, so a pole made of 30 pieces draws as one.
static func merge(part_list: Array) -> ArrayMesh:
	var by_mat := {}
	var order: Array = []
	for p: Dictionary in part_list:
		var mesh: Mesh = p.mesh
		for si in mesh.get_surface_count():
			var mat := mesh.surface_get_material(si)
			var k: Variant = mat if mat else "none"
			if not by_mat.has(k):
				var st := SurfaceTool.new()
				by_mat[k] = st
				order.append(k)
			(by_mat[k] as SurfaceTool).append_from(mesh, si, p.xform)
	var out := ArrayMesh.new()
	for k: Variant in order:
		var st: SurfaceTool = by_mat[k]
		st.commit(out)
		if k is Material:
			out.surface_set_material(out.get_surface_count() - 1, k)
	return out


## Places one merged mesh at every transform, split into square tiles so each tile is culled and faded on
## its own (a single city-wide MultiMesh would be judged by its centre and vanish or never fade).
## `tint`, if not white, is multiplied into the albedo of every instance (e.g. one batch of shutters painted blue).
static func scatter(parent: Node3D, name: String, part_list: Array, places: Array[Transform3D], fade_m := 0.0,
		shadows := true, tint := Color.WHITE) -> void:
	if places.is_empty():
		return
	const TILE := 160.0
	var mesh: Mesh = part_list[0].mesh if part_list.size() == 1 and (part_list[0].xform as Transform3D).is_equal_approx(Transform3D()) else merge(part_list)
	var tiles := {}
	for k in places.size():
		var o := places[k].origin
		var key := Vector2i(floori(o.x / TILE), floori(o.z / TILE))
		if not tiles.has(key):
			tiles[key] = []
		(tiles[key] as Array).append(k)
	var override: Material = null
	if tint != Color.WHITE:
		var src := mesh.surface_get_material(0)
		if src is BaseMaterial3D:
			var m := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
			m.albedo_color = m.albedo_color * tint
			override = m
	for key: Vector2i in tiles:
		var ids: Array = tiles[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = ids.size()
		for j in ids.size():
			mm.set_instance_transform(j, places[ids[j]])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d_%d" % [name, key.x, key.y]
		mmi.multimesh = mm
		if override:
			mmi.material_override = override
		if fade_m > 0.0:
			mmi.visibility_range_end = fade_m + TILE * 0.71
			mmi.visibility_range_end_margin = fade_m * 0.15
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		# Small repeated props stay out of SDFGI's voxel scene: they add little light and cost a lot to voxelize.
		mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		if not shadows:
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mmi)
