class_name CameraRig
extends Node3D
## Third-person camera on a spring arm: mouse or right stick to look, pulls in when a wall is behind the
## target, eases behind the movement direction when you stop steering it.

@export var distance := 2.2
@export var height := 0.55
@export var sensitivity := 0.0025
@export var min_pitch := -60.0
@export var max_pitch := 35.0

var target: Node3D
var yaw := 0.0
var pitch := -12.0
var camera: Camera3D
var _arm: SpringArm3D
var _idle := 0.0


func _ready() -> void:
	_arm = SpringArm3D.new()
	_arm.spring_length = distance
	_arm.margin = 0.2
	var probe := SphereShape3D.new()
	probe.radius = 0.25
	_arm.shape = probe
	add_child(_arm)
	camera = Camera3D.new()
	camera.fov = 68.0
	camera.far = 3000.0
	_arm.add_child(camera)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * sensitivity
		pitch = clampf(pitch - rad_to_deg(event.relative.y * sensitivity), min_pitch, max_pitch)
		_idle = 0.0
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(dt: float) -> void:
	if not target:
		return
	var stick := Input.get_joy_axis(0, JOY_AXIS_RIGHT_X)
	if absf(stick) > 0.15:
		yaw -= stick * 2.5 * dt
		_idle = 0.0
	_idle += dt
	var body := target as CharacterBody3D
	if body and _idle > 1.2:
		var v := Vector3(body.velocity.x, 0, body.velocity.z)
		if v.length() > 1.0:
			yaw = lerp_angle(yaw, atan2(-v.x, -v.z), minf(1.0, 2.0 * dt))
	global_position = global_position.lerp(target.global_position + Vector3(0, height, 0), minf(1.0, 12.0 * dt))
	rotation = Vector3(deg_to_rad(pitch), yaw, 0)
	if target.has_method("set") and "camera_yaw" in target:
		target.set("camera_yaw", yaw)


## Change how far behind the target the camera sits (on foot vs driving).
func set_distance(d: float) -> void:
	distance = d
	if _arm:
		_arm.spring_length = d
