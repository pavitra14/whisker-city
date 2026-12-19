class_name Car
extends VehicleBody3D
## A small Indian city hatchback with real-world numbers: about 880 kg, 67 hp (50 kW), front-wheel drive,
## 0-100 km/h in about 13 s, 2.4 m wheelbase. Godot's ray-cast wheels give suspension, grip and slides.
## The body is built from simple shapes for now; a scanned or modelled car replaces it later.

const MAX_ENGINE_FORCE := 2300.0 # N at the wheels in first gear, falls with speed
const MAX_BRAKE := 32.0
const MAX_STEER := deg_to_rad(32)
const TOP_SPEED := 42.0 # m/s, ~150 km/h

@export var paint := Color(0.55, 0.05, 0.06)
var driver_inside := false
var _steer := 0.0


func _ready() -> void:
	mass = 880.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 0.35, 0.15)
	var body_shape := BoxShape3D.new()
	body_shape.size = Vector3(1.6, 0.9, 3.7)
	var cs := CollisionShape3D.new()
	cs.shape = body_shape
	cs.position = Vector3(0, 0.75, 0)
	add_child(cs)
	_build_body()
	for spec: Array in [[Vector3(-0.72, 0.35, 1.2), true], [Vector3(0.72, 0.35, 1.2), true],
			[Vector3(-0.72, 0.35, -1.2), false], [Vector3(0.72, 0.35, -1.2), false]]:
		var w := VehicleWheel3D.new()
		w.position = spec[0]
		w.use_as_steering = spec[1]
		w.use_as_traction = spec[1] # front-wheel drive
		w.wheel_radius = 0.29
		w.wheel_rest_length = 0.16
		w.suspension_travel = 0.18
		w.suspension_stiffness = 38.0
		w.suspension_max_force = 9000.0
		w.damping_compression = 0.9
		w.damping_relaxation = 1.1
		w.wheel_friction_slip = 2.6
		w.wheel_roll_influence = 0.25
		var tyre := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.29
		cm.bottom_radius = 0.29
		cm.height = 0.18
		tyre.mesh = cm
		tyre.rotation = Vector3(0, 0, PI / 2)
		var tm := StandardMaterial3D.new()
		tm.albedo_color = Color(0.03, 0.03, 0.03)
		tm.roughness = 0.8
		tyre.material_override = tm
		w.add_child(tyre)
		add_child(w)


func _physics_process(dt: float) -> void:
	var throttle := 0.0
	var brake_in := 0.0
	var steer_in := 0.0
	if driver_inside:
		throttle = Input.get_action_strength("move_forward")
		brake_in = Input.get_action_strength("move_back")
		steer_in = Input.get_action_strength("move_left") - Input.get_action_strength("move_right")
	var fwd_speed := linear_velocity.dot(global_basis.z)
	# Speed-sensitive steering: less lock at speed, like a real car.
	var lock := MAX_STEER * lerpf(1.0, 0.35, clampf(absf(fwd_speed) / 30.0, 0.0, 1.0))
	_steer = move_toward(_steer, steer_in * lock, 2.5 * dt)
	steering = _steer
	var power := MAX_ENGINE_FORCE * clampf(1.0 - absf(fwd_speed) / TOP_SPEED, 0.05, 1.0)
	if brake_in > 0.0 and fwd_speed > 1.0:
		engine_force = 0.0
		brake = MAX_BRAKE * brake_in
	elif brake_in > 0.0:
		engine_force = -power * 0.5 * brake_in # reverse
		brake = 0.0
	else:
		engine_force = power * throttle
		brake = 0.0
	if driver_inside and Input.is_action_pressed("handbrake"):
		brake = MAX_BRAKE * 0.6


func _build_body() -> void:
	var paint_mat := StandardMaterial3D.new()
	paint_mat.albedo_color = paint
	paint_mat.metallic = 0.5
	paint_mat.roughness = 0.3
	paint_mat.clearcoat_enabled = true
	paint_mat.clearcoat = 1.0
	paint_mat.clearcoat_roughness = 0.05
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.05, 0.07, 0.08)
	glass.metallic = 0.2
	glass.roughness = 0.05
	_box(Vector3(1.62, 0.55, 3.7), Vector3(0, 0.62, 0), paint_mat)
	_box(Vector3(1.45, 0.5, 1.9), Vector3(0, 1.12, -0.25), glass)
	_box(Vector3(1.5, 0.06, 1.95), Vector3(0, 1.39, -0.25), paint_mat)
	var lamp := StandardMaterial3D.new()
	lamp.emission_enabled = true
	lamp.emission = Color(1, 0.95, 0.85)
	lamp.emission_energy_multiplier = 8.0
	for x in [-0.6, 0.6]:
		_box(Vector3(0.3, 0.12, 0.05), Vector3(x, 0.72, 1.86), lamp)
		var head := SpotLight3D.new()
		head.position = Vector3(x, 0.72, 1.9)
		head.rotation = Vector3(deg_to_rad(-4), PI, 0)
		head.spot_range = 45.0
		head.spot_angle = 28.0
		head.light_energy = 6.0
		head.light_volumetric_fog_energy = 1.5
		add_child(head)
	var tail := StandardMaterial3D.new()
	tail.emission_enabled = true
	tail.emission = Color(1, 0.05, 0.03)
	tail.emission_energy_multiplier = 4.0
	for x in [-0.62, 0.62]:
		_box(Vector3(0.28, 0.12, 0.05), Vector3(x, 0.78, -1.86), tail)


func _box(size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	add_child(mi)
