class_name CatPlayer
extends CharacterBody3D
## Tim Tim on foot. Real-world numbers: a domestic cat trots at about 3 m/s, sprints at up to 13 m/s for a
## few seconds and can jump about 1.5 m straight up. Stamina limits sprinting. Movement is camera-relative.

const WALK_SPEED := 2.8
const RUN_SPEED := 9.5
const ACCEL := 22.0
const AIR_ACCEL := 5.0
const JUMP_VELOCITY := 5.6 # ~1.6 m apex
const TURN_RATE := 10.0
const STAMINA_DRAIN := 0.22 # per second while sprinting
const STAMINA_REGEN := 0.12

var stamina := 1.0
var camera_yaw := 0.0 ## set by the camera rig, radians
var controls_enabled := true
var _model: Node3D
var _anim: AnimationPlayer
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)


func _ready() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.22
	shape.height = 0.6
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = Vector3(0, 0.3, 0)
	add_child(cs)
	floor_snap_length = 0.35
	floor_max_angle = deg_to_rad(50)
	var scene := load("res://assets/characters/timtim/tim_tim.glb") as PackedScene
	_model = scene.instantiate()
	# The source model is about 1 unit long; a real tabby is about 0.46 m from nose to tail base.
	_model.scale = Vector3.ONE * 0.5
	add_child(_model)
	_anim = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim:
		for clip in ["Idle", "Walk", "Run"]:
			var a := _anim.get_animation(clip)
			if a:
				a.loop_mode = Animation.LOOP_LINEAR
		_anim.play("Idle")


func _physics_process(dt: float) -> void:
	var input := Vector2.ZERO
	var sprint := false
	if controls_enabled:
		input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		sprint = Input.is_action_pressed("sprint") and stamina > 0.05
	var dir := Vector3(input.x, 0, input.y).rotated(Vector3.UP, camera_yaw)
	var target_speed := (RUN_SPEED if sprint else WALK_SPEED) * minf(1.0, input.length())
	var hv := Vector3(velocity.x, 0, velocity.z)
	var accel := ACCEL if is_on_floor() else AIR_ACCEL
	hv = hv.move_toward(dir * target_speed, accel * dt)
	velocity.x = hv.x
	velocity.z = hv.z
	if not is_on_floor():
		velocity.y -= _gravity * dt
	elif controls_enabled and Input.is_action_just_pressed("jump"):
		velocity.y = JUMP_VELOCITY
		_play("Jump")
	if sprint and hv.length() > 1.0:
		stamina = maxf(0.0, stamina - STAMINA_DRAIN * dt)
	else:
		stamina = minf(1.0, stamina + STAMINA_REGEN * dt)
	move_and_slide()

	if hv.length() > 0.2:
		var want := atan2(hv.x, hv.z)
		_model.rotation.y = lerp_angle(_model.rotation.y, want, minf(1.0, TURN_RATE * dt))
	if is_on_floor():
		var speed := hv.length()
		if speed > 5.0:
			_play("Run", speed / RUN_SPEED * 1.4)
		elif speed > 0.3:
			_play("Walk", speed / WALK_SPEED)
		else:
			_play("Idle")


func _play(clip: String, speed := 1.0) -> void:
	if not _anim or not _anim.has_animation(clip):
		return
	if _anim.current_animation != clip:
		_anim.play(clip, 0.2)
	_anim.speed_scale = clampf(speed, 0.4, 2.2)
