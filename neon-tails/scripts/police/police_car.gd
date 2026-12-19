class_name PoliceCar
extends Car
## An Omnicanis patrol car: the same saloon in navy and white with a roof light bar that flashes red and
## blue. It drives straight for the player (or the last place they were seen), backs out when stuck, and
## reports a sighting when it has a clear view within 45 m. Lumo can stall it (group "hackable").

var _siren: MotorSound
var _bar_r: OmniLight3D
var _bar_b: OmniLight3D
var _bar_mat_r: StandardMaterial3D
var _bar_mat_b: StandardMaterial3D
var _t := 0.0
var _stuck := 0.0
var _reverse := 0.0
var _stalled := 0.0
var _leaving := false


func _init() -> void:
	paint = Color(0.04, 0.07, 0.16)


func _ready() -> void:
	super._ready()
	add_to_group("hackable")
	_siren = MotorSound.new()
	_siren.file = "siren_loop.ogg"
	_siren.always = true
	_siren.base_db = -4.0
	_siren.max_distance = 160.0
	add_child(_siren)
	_bar_mat_r = _bar(Color(1, 0.05, 0.05), -0.25)
	_bar_mat_b = _bar(Color(0.1, 0.3, 1.0), 0.25)
	_bar_r = OmniLight3D.new()
	_bar_r.light_color = Color(1, 0.08, 0.06)
	_bar_r.omni_range = 16.0
	_bar_r.position = Vector3(-0.3, 1.5, -0.2)
	add_child(_bar_r)
	_bar_b = OmniLight3D.new()
	_bar_b.light_color = Color(0.15, 0.35, 1.0)
	_bar_b.omni_range = 16.0
	_bar_b.position = Vector3(0.3, 1.5, -0.2)
	add_child(_bar_b)


func _bar(col: Color, x: float) -> StandardMaterial3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.45, 0.09, 0.22)
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = col * 0.4
	m.emission_enabled = true
	m.emission = col
	mi.material_override = m
	mi.position = Vector3(x, 1.36, -0.2)
	add_child(mi)
	return m


func hack() -> String:
	_stalled = 10.0
	return "Patrol car stalled for 10 seconds"


func hack_label() -> String:
	return "patrol car"


func leave() -> void:
	_leaving = true


func _process(dt: float) -> void:
	_t += dt
	var on := _stalled <= 0.0
	_siren.on = on
	var a := on and fmod(_t, 0.6) < 0.3
	var b := on and not a
	_bar_r.light_energy = 6.0 if a else 0.0
	_bar_b.light_energy = 6.0 if b else 0.0
	_bar_mat_r.emission_energy_multiplier = 12.0 if a else 0.3
	_bar_mat_b.emission_energy_multiplier = 12.0 if b else 0.3
	var tgt := Heat.target()
	if tgt and on and _sees(tgt):
		Heat.sighting(tgt.global_position)
	if _leaving and tgt and global_position.distance_to(tgt.global_position) > 160.0:
		queue_free()


func handbrake_input() -> bool:
	return false


func drive_input(dt: float) -> Vector3:
	if _stalled > 0.0:
		_stalled -= dt
		return Vector3(0, 0.6, 0)
	var tgt := Heat.target()
	var goal := Heat.last_seen if (Heat.unseen_time > 1.0 or not tgt) else tgt.global_position
	if _leaving:
		goal = global_position + global_basis.z * 50.0
	var to := goal - global_position
	to.y = 0.0
	var fwd := global_basis.z
	fwd.y = 0.0
	var ang := fwd.signed_angle_to(to, Vector3.UP)
	var speed := linear_velocity.length()
	if _reverse > 0.0:
		_reverse -= dt
		return Vector3(0, 1.0, -signf(ang))
	if speed < 1.0 and to.length() > 8.0:
		_stuck += dt
		if _stuck > 2.0:
			_stuck = 0.0
			_reverse = 1.4
	else:
		_stuck = 0.0
	var dist := to.length()
	var throttle := 1.0 if dist > 25.0 else clampf(dist / 25.0, 0.0, 1.0) * 0.6
	if absf(ang) > 1.2 and speed > 8.0:
		return Vector3(0, 0.7, clampf(ang * 1.5, -1, 1))
	return Vector3(throttle, 0.0, clampf(ang * 1.5, -1.0, 1.0))


func _sees(tgt: Node3D) -> bool:
	var from := global_position + Vector3(0, 1.3, 0)
	var to := tgt.global_position + Vector3(0, 0.4, 0)
	if from.distance_to(to) > (22.0 if Heat.is_dark(to) else 45.0):
		return false
	var q := PhysicsRayQueryParameters3D.create(from, to)
	var ex: Array[RID] = [get_rid()]
	if tgt is CollisionObject3D:
		ex.append((tgt as CollisionObject3D).get_rid())
	q.exclude = ex
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()
