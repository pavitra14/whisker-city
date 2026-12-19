class_name Car
extends VehicleBody3D
## The Vahana: a 2089 electric saloon. Real-world numbers for a mid-size EV: about 1,650 kg with the battery
## low in the floor, 150 kW rear motor, 0-100 km/h in about 7 s, 2.8 m wheelbase, 205 km/h limited.
## Godot's ray-cast wheels give suspension, grip and slides. The body is a detailed glTF model (Khronos
## "Car Concept", CC BY 4.0, built from a CC0 model by Unity Fan) with the Khronos logos taken out and our own
## number plate; see README credits.

const MODEL := "res://assets/vehicles/concept_car/concept_car.gltf"
const MAX_ENGINE_FORCE := 5200.0 # N at the wheels from rest, falls with speed (constant power)
const MAX_BRAKE := 60.0
const MAX_STEER := deg_to_rad(34)
const TOP_SPEED := 57.0 # m/s, ~205 km/h
## Wheel centres in the model (metres): front axle at +z, rear at -z.
const WHEELS := {
	"WheelFrontL": [Vector3(0.98, 0.38, 1.49), true],
	"WheelFrontR": [Vector3(-0.98, 0.38, 1.49), true],
	"WheelRearL": [Vector3(0.99, 0.38, -1.31), false],
	"WheelRearR": [Vector3(-0.99, 0.38, -1.31), false],
}
const RADIUS := 0.41

## Body colour; null keeps the model's own candy red.
@export var paint: Variant = null
var _heads: Array[SpotLight3D] = []
var driver_inside := false
## A parked car holds its brakes and ignores any driver logic (used for photo-mode shots).
var parked := false
var _steer := 0.0
var _brake_mat: StandardMaterial3D


func _ready() -> void:
	_add_sounds()
	mass = 1650.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 0.42, 0.05)
	var body_shape := BoxShape3D.new()
	body_shape.size = Vector3(1.95, 0.95, 4.3)
	var cs := CollisionShape3D.new()
	cs.shape = body_shape
	cs.position = Vector3(0, 0.72, 0.1)
	add_child(cs)
	var model: Node3D = (load(MODEL) as PackedScene).instantiate()
	model.name = "Body"
	add_child(model)
	_dress(model)
	for wheel_name: String in WHEELS:
		var spec: Array = WHEELS[wheel_name]
		var w := VehicleWheel3D.new()
		w.name = wheel_name
		w.position = spec[0]
		w.use_as_steering = spec[1]
		w.use_as_traction = not spec[1] # rear-wheel drive
		w.wheel_radius = RADIUS
		w.wheel_rest_length = 0.14
		w.suspension_travel = 0.16
		w.suspension_stiffness = 45.0
		w.suspension_max_force = 16000.0
		w.damping_compression = 1.2
		w.damping_relaxation = 1.5
		w.wheel_friction_slip = 3.0
		w.wheel_roll_influence = 0.2
		add_child(w)
		# Move the model's wheel (tyre, rim, brake disc) under the physics wheel so it spins and steers.
		var visual := model.find_child(wheel_name, true, false) as Node3D
		if visual:
			var g := visual.global_transform
			visual.get_parent().remove_child(visual)
			w.add_child(visual)
			visual.transform = w.transform.affine_inverse() * (global_transform.affine_inverse() * g)
	_add_lights()


## Paint, glass and a hidden steering-wheel badge.
func _dress(model: Node) -> void:
	_extra_dress(model)
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.name == "InteriorSteeringEmblem":
			mi.visible = false
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if not m:
				continue
			if paint != null and m.resource_name.begins_with("Paint 1"):
				var p := m.duplicate() as BaseMaterial3D
				p.albedo_color = paint
				mi.set_surface_override_material(s, p)
			elif m.resource_name == "Brakelight":
				_brake_mat = m.duplicate() as StandardMaterial3D
				mi.set_surface_override_material(s, _brake_mat)


## For subclasses (the police car adds its light bar).
func _extra_dress(_model: Node) -> void:
	pass


func _add_lights() -> void:
	for x in [-0.62, 0.62]:
		var head := SpotLight3D.new()
		head.position = Vector3(x, 0.68, 2.25)
		head.rotation = Vector3(deg_to_rad(-4), PI, 0)
		head.spot_range = 55.0
		head.spot_angle = 26.0
		head.light_energy = 7.0 * maxf(Atmosphere.night_amount, 0.15)
		_heads.append(head)
		head.light_color = Color(0.9, 0.95, 1.0)
		head.light_volumetric_fog_energy = 1.5
		head.shadow_enabled = true
		add_child(head)
	Events.time_changed.connect(func(_h: float, night: float) -> void:
		for h in _heads:
			h.light_energy = 7.0 * maxf(night, 0.15))
	var tail := OmniLight3D.new()
	tail.position = Vector3(0, 0.95, -2.1)
	tail.light_color = Color(1.0, 0.08, 0.05)
	tail.light_energy = 0.8
	tail.omni_range = 3.5
	add_child(tail)


## Throttle, brake and steering (x, y, z), each 0..1 (steering -1..1, left positive). The player drives
## through the keys; PoliceCar overrides this with its pursuit logic.
func drive_input(_dt: float) -> Vector3:
	if not driver_inside:
		return Vector3.ZERO
	return Vector3(Input.get_action_strength("move_forward"), Input.get_action_strength("move_back"),
		Input.get_action_strength("move_left") - Input.get_action_strength("move_right"))


func handbrake_input() -> bool:
	return driver_inside and Input.is_action_pressed("handbrake")


func _physics_process(dt: float) -> void:
	var inp := Vector3(0, 1, 0) if parked else drive_input(dt)
	var throttle := inp.x
	var brake_in := inp.y
	var steer_in := inp.z
	var fwd_speed := linear_velocity.dot(global_basis.z)
	# Speed-sensitive steering: less lock at speed, like a real car.
	var lock := MAX_STEER * lerpf(1.0, 0.3, clampf(absf(fwd_speed) / 30.0, 0.0, 1.0))
	_steer = move_toward(_steer, steer_in * lock, 2.5 * dt)
	steering = _steer
	# An electric motor: full torque from rest, then constant power (force falls as 1/speed).
	var power := MAX_ENGINE_FORCE * clampf(9.0 / maxf(absf(fwd_speed), 9.0), 0.0, 1.0) * clampf((TOP_SPEED - absf(fwd_speed)) / 5.0, 0.0, 1.0)
	var braking := false
	if brake_in > 0.0 and fwd_speed > 1.0:
		engine_force = 0.0
		brake = MAX_BRAKE * brake_in
		braking = true
	elif brake_in > 0.0:
		engine_force = -power * 0.4 * brake_in # reverse
		brake = 0.0
	else:
		engine_force = power * throttle
		brake = 0.0
	if parked:
		engine_force = 0.0
		brake = MAX_BRAKE
	elif handbrake_input():
		brake = MAX_BRAKE * 0.6
		braking = true
	if _brake_mat:
		_brake_mat.emission_energy_multiplier = 6.0 if braking else 1.5


## The motor's whine (electric, so silent at rest) and the hiss of tyres on wet tarmac.
func _add_sounds() -> void:
	var motor := MotorSound.new()
	motor.file = "ev_loop.ogg"
	motor.idle = 0.0
	motor.base_db = -10.0
	motor.pitch_min = 0.55
	motor.pitch_max = 2.3
	add_child(motor)
	var tyres := MotorSound.new()
	tyres.file = "tyre_loop.ogg"
	tyres.idle = 0.0
	tyres.base_db = -8.0
	tyres.pitch_min = 0.7
	tyres.pitch_max = 1.4
	add_child(tyres)
