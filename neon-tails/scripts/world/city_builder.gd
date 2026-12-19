class_name CityBuilder
extends Node3D
## Builds one slice of Jabalpur from the files tools/jabalpur/build_slice.py writes:
## terrain (heightmap mesh + collision) and every building as extruded walls and a flat roof.
## Buildings are merged into square chunks so the whole slice draws in a few hundred calls.

const CHUNK_M := 100.0
const SINK_M := 0.6 ## walls start this far below ground so slopes never show a gap
const STOREY_M := 3.2
const PARAPET_M := 0.9 ## flat roofs sit this far below the top of the walls
const CHHAJJA_DEPTH := 0.55 ## the concrete sunshade over windows on most Indian buildings

@export var slice_dir := "res://data/city/wright_town"

var terrain_heights := PackedFloat32Array()
var terrain_w := 0
var terrain_d := 0
var terrain_spacing := 8.0
var terrain_origin := Vector2.ZERO
var buildings: Array = []
## Footprints (local metres) and heights, kept for other systems (signs, spawn points).
var footprints: Array[PackedVector2Array] = []
var heights: PackedFloat32Array = []
var bases: PackedFloat32Array = []

var _facade_mat: ShaderMaterial
var _street: StreetKit
var _seeds: PackedFloat32Array = []
var _ground_mat: ShaderMaterial


func build() -> void:
	_facade_mat = ShaderMaterial.new()
	_facade_mat.shader = load("res://shaders/facade.gdshader")
	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = load("res://shaders/ground.gdshader")
	var m := "res://assets/materials/"
	_facade_mat.set_shader_parameter("plaster_albedo", load(m + "beige_wall_001/albedo.jpg"))
	_facade_mat.set_shader_parameter("plaster_normal", load(m + "beige_wall_001/normal.jpg"))
	_facade_mat.set_shader_parameter("plaster_rough", load(m + "beige_wall_001/rough.jpg"))
	_facade_mat.set_shader_parameter("roof_albedo", load(m + "concrete_floor_worn_001/albedo.jpg"))
	_facade_mat.set_shader_parameter("roof_normal", load(m + "concrete_floor_worn_001/normal.jpg"))
	_ground_mat.set_shader_parameter("asphalt_albedo", load(m + "asphalt_02/albedo.jpg"))
	_ground_mat.set_shader_parameter("asphalt_normal", load(m + "asphalt_02/normal.jpg"))
	_ground_mat.set_shader_parameter("asphalt_rough", load(m + "asphalt_02/rough.jpg"))
	_ground_mat.set_shader_parameter("mud_albedo", load(m + "brown_mud_dry/albedo.jpg"))
	_ground_mat.set_shader_parameter("mud_normal", load(m + "brown_mud_dry/normal.jpg"))
	_load_terrain()
	_build_terrain()
	_load_buildings()


## Second step, once streets are known: `street` (a StreetKit, may be null) says which walls face a street,
## so those get shopfronts on the ground floor and the rest get houses' windows and doors.
func build_buildings(street: StreetKit) -> void:
	_street = street
	_build_buildings()


## Ground height (metres above the slice's lowest point) at local x/z, bilinear.
func ground_height(x: float, z: float) -> float:
	if terrain_w == 0:
		return 0.0
	var fx := clampf((x - terrain_origin.x) / terrain_spacing, 0.0, terrain_w - 1.001)
	# The terrain grid's first row is the NORTH edge, i.e. the most negative z.
	var fz := clampf((z - terrain_origin.y) / terrain_spacing, 0.0, terrain_d - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var h00 := terrain_heights[iz * terrain_w + ix]
	var h10 := terrain_heights[iz * terrain_w + ix + 1]
	var h01 := terrain_heights[(iz + 1) * terrain_w + ix]
	var h11 := terrain_heights[(iz + 1) * terrain_w + ix + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


func _load_terrain() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(slice_dir + "/terrain.json"))
	terrain_w = int(meta.width)
	terrain_d = int(meta.depth)
	terrain_spacing = float(meta.spacing)
	terrain_origin = Vector2(meta.origin[0], meta.origin[1])
	var bytes := FileAccess.get_file_as_bytes(slice_dir + "/terrain.bin")
	terrain_heights = bytes.to_float32_array()


func _build_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in terrain_d:
		for x in terrain_w:
			var px := terrain_origin.x + x * terrain_spacing
			var pz := terrain_origin.y + z * terrain_spacing
			st.set_uv(Vector2(px, pz))
			st.add_vertex(Vector3(px, terrain_heights[z * terrain_w + x], pz))
	for z in terrain_d - 1:
		for x in terrain_w - 1:
			var i := z * terrain_w + x
			# Clockwise seen from above = front face up in Godot.
			st.add_index(i)
			st.add_index(i + 1)
			st.add_index(i + terrain_w)
			st.add_index(i + 1)
			st.add_index(i + terrain_w + 1)
			st.add_index(i + terrain_w)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = st.commit()
	var mask := load(slice_dir + "/mask.png") as Texture2D
	_ground_mat.set_shader_parameter("built_mask", mask)
	_ground_mat.set_shader_parameter("slice_origin", terrain_origin)
	_ground_mat.set_shader_parameter("slice_size", (terrain_w - 1) * terrain_spacing)
	mi.material_override = _ground_mat
	add_child(mi)

	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	var shape := HeightMapShape3D.new()
	shape.map_width = terrain_w
	shape.map_depth = terrain_d
	shape.map_data = terrain_heights
	var cs := CollisionShape3D.new()
	cs.shape = shape
	# HeightMapShape3D is centred and 1 m per cell: scale it to the grid spacing.
	cs.scale = Vector3(terrain_spacing, 1.0, terrain_spacing)
	cs.position = Vector3(terrain_origin.x + (terrain_w - 1) * terrain_spacing * 0.5, 0.0,
		terrain_origin.y + (terrain_d - 1) * terrain_spacing * 0.5)
	body.add_child(cs)
	add_child(body)


func _load_buildings() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(slice_dir + "/buildings.json"))
	buildings = data.buildings
	for b: Dictionary in buildings:
		var flat: Array = b.p
		var ring := PackedVector2Array()
		for i in range(0, flat.size(), 2):
			ring.append(Vector2(flat[i], flat[i + 1]))
		if ring.size() < 3:
			continue
		footprints.append(ring)
		heights.append(float(b.h))
		bases.append(float(b.g))
		_seeds.append(float(b.s) / 997.0)


func _build_buildings() -> void:
	var tools := {} # Vector2i chunk -> SurfaceTool
	var faces := {} # Vector2i chunk -> PackedVector3Array for collision
	for bi in footprints.size():
		var ring := footprints[bi]
		var h := heights[bi]
		var base := bases[bi]
		var c := Vector2.ZERO
		for v in ring:
			c += v
		c /= ring.size()
		var key := Vector2i(floori(c.x / CHUNK_M), floori(c.y / CHUNK_M))
		if not tools.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
			tools[key] = st
			faces[key] = PackedVector3Array()
		_add_building(tools[key], faces[key], ring, c, base, h, _seeds[bi], bi)

	for key: Vector2i in tools:
		var st: SurfaceTool = tools[key]
		st.generate_tangents()
		var mi := MeshInstance3D.new()
		mi.name = "Chunk_%d_%d" % [key.x, key.y]
		mi.mesh = st.commit()
		mi.material_override = _facade_mat
		mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		add_child(mi)
		var body := StaticBody3D.new()
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces[key])
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		mi.add_child(body)


## CUSTOM0 on wall vertices: x = where this wall starts along the perimeter, y = its length,
## z = a key for this wall (building * 64 + edge) that the shader and StreetKit hash the same way,
## w = 0 if it faces no street, 1 a side street, 2 a main road.
func _add_building(st: SurfaceTool, col: PackedVector3Array, ring: PackedVector2Array, centre: Vector2,
		base: float, h: float, seed_v: float, index: int) -> void:
	var y0 := base - SINK_M
	var y1 := base + h
	var color := Color(seed_v, 0.0, clampf(h / 64.0, 0.0, 1.0))
	var run := 0.0
	var n := ring.size()
	for i in n:
		var a := ring[i]
		var b := ring[(i + 1) % n]
		var edge := b - a
		var length := edge.length()
		if length < 0.05:
			continue
		var normal2 := Vector2(edge.y, -edge.x).normalized()
		if normal2.dot((a + b) * 0.5 - centre) < 0.0:
			normal2 = -normal2
		var nrm := Vector3(normal2.x, 0.0, normal2.y)
		var p0 := Vector3(a.x, y0, a.y)
		var p1 := Vector3(b.x, y0, b.y)
		var p2 := Vector3(b.x, y1, b.y)
		var p3 := Vector3(a.x, y1, a.y)
		var uv0 := Vector2(run, -SINK_M)
		var uv1 := Vector2(run + length, -SINK_M)
		var uv2 := Vector2(run + length, h)
		var uv3 := Vector2(run, h)
		var street := float(_street.street_class(a, b, normal2)) if _street else 0.0
		var custom := Color(run, length, float(index * 64 + mini(i, 63)), street)
		for pair: Array in [[p0, uv0], [p3, uv3], [p2, uv2], [p0, uv0], [p2, uv2], [p1, uv1]]:
			st.set_custom(0, custom)
			st.set_color(color)
			st.set_normal(nrm)
			st.set_uv(pair[1])
			st.add_vertex(pair[0])
		col.append_array([p0, p3, p2, p0, p2, p1])
		run += length

	var idx := Geometry2D.triangulate_polygon(ring)
	if idx.is_empty():
		var hull := Geometry2D.convex_hull(ring)
		ring = hull.slice(0, hull.size() - 1)
		idx = Geometry2D.triangulate_polygon(ring)
	st.set_custom(0, Color(0, 0, 0, 0))
	var roof_color := Color(seed_v, 1.0, clampf(h / 64.0, 0.0, 1.0))
	var roof_y := y1 - (PARAPET_M if h > 4.5 else 0.0)
	for k in idx:
		var v := ring[k]
		st.set_color(roof_color)
		st.set_normal(Vector3.UP)
		st.set_uv(v)
		st.add_vertex(Vector3(v.x, roof_y, v.y))
		col.append(Vector3(v.x, roof_y, v.y))
	_add_ledges(st, ring, centre, base, h, seed_v)


## Horizontal concrete ledges: a sunshade (chhajja) over each upper floor's windows, or a thin floor band,
## and on some buildings a balcony slab with a low wall along the longest side.
func _add_ledges(st: SurfaceTool, ring: PackedVector2Array, centre: Vector2, base: float, h: float, seed_v: float) -> void:
	var floors := int(h / STOREY_M)
	if floors < 2:
		return
	var trim := Color(seed_v, 0.5, clampf(h / 64.0, 0.0, 1.0))
	var r := fposmod(seed_v * 7.13, 1.0)
	var depth := CHHAJJA_DEPTH if r < 0.7 else 0.14
	var thick := 0.1 if r < 0.7 else 0.22
	var longest := 0
	var best := 0.0
	for i in ring.size():
		var l := ring[i].distance_to(ring[(i + 1) % ring.size()])
		if l > best:
			best = l
			longest = i
	var balconies := fposmod(seed_v * 3.7, 1.0) < 0.35 and best > 5.0
	for f in range(1, floors):
		var y := base + f * STOREY_M + (2.55 if depth > 0.3 else 0.0)
		if y > base + h - PARAPET_M - 0.3:
			break
		for i in ring.size():
			var a := ring[i]
			var b := ring[(i + 1) % ring.size()]
			if a.distance_to(b) < 1.2:
				continue
			var n := Vector2((b - a).y, -(b - a).x).normalized()
			if n.dot((a + b) * 0.5 - centre) < 0.0:
				n = -n
			var d := depth
			if balconies and i == longest:
				d = 1.1
			_slab(st, a, b, n, y, d, thick, trim)
			if balconies and i == longest:
				# low balcony wall standing on the slab edge
				_wall_strip(st, a + n * d, b + n * d, y + thick, y + thick + 1.0, n, trim)


func _slab(st: SurfaceTool, a: Vector2, b: Vector2, n: Vector2, y: float, depth: float, thick: float, color: Color) -> void:
	var a2 := a + n * depth
	var b2 := b + n * depth
	var top := y + thick
	var quads := [
		[Vector3(a.x, top, a.y), Vector3(b.x, top, b.y), Vector3(b2.x, top, b2.y), Vector3(a2.x, top, a2.y), Vector3.UP],
		[Vector3(a.x, y, a.y), Vector3(a2.x, y, a2.y), Vector3(b2.x, y, b2.y), Vector3(b.x, y, b.y), Vector3.DOWN],
		[Vector3(a2.x, y, a2.y), Vector3(a2.x, top, a2.y), Vector3(b2.x, top, b2.y), Vector3(b2.x, y, b2.y), Vector3(n.x, 0, n.y)],
	]
	for q: Array in quads:
		_quad(st, q[0], q[1], q[2], q[3], q[4], color)


func _wall_strip(st: SurfaceTool, a: Vector2, b: Vector2, y0: float, y1: float, n: Vector2, color: Color) -> void:
	_quad(st, Vector3(a.x, y0, a.y), Vector3(a.x, y1, a.y), Vector3(b.x, y1, b.y), Vector3(b.x, y0, b.y), Vector3(n.x, 0, n.y), color)


func _quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, nrm: Vector3, color: Color) -> void:
	for p: Vector3 in [p0, p1, p2, p0, p2, p3]:
		st.set_color(color)
		st.set_normal(nrm)
		st.set_uv(Vector2(p.x + p.z, p.y))
		st.add_vertex(p)
