class_name OmniDrone
extends Node3D
## An Omnicanis surveillance drone: a quad-rotor with red and blue strobes and a searchlight that cuts a
## visible cone through the rain. It searches around where the player was last seen, sweeping its beam, and
## reports a sighting when the player is inside the beam (or right under it) with a clear line of sight.
## Lumo can blind it for a while (it is in the "hackable" group).

const CRUISE_HEIGHT := 17.0
const SPEED := 9.0
const BEAM_ANGLE := 15.0 # degrees, half-angle of the searchlight cone
const BEAM_RANGE := 60.0

var _light: SpotLight3D
var _strobe_r: OmniLight3D
var _strobe_b: OmniLight3D
var _rotors: Array[MeshInstance3D] = []
var _t := 0.0
var _orbit := randf() * TAU
var _blind := 0.0
var _leaving := false
var _aim := Vector3.ZERO


func _ready() -> void:
	add_to_group("hackable")
	var rotors := MotorSound.new()
	rotors.file = "drone_loop.ogg"
	rotors.always = true
	rotors.base_db = -9.0
	rotors.max_distance = 50.0
	add_child(rotors)
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.7, 0.18, 0.7)
	body.mesh = bm
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.06, 0.065, 0.07)
	dark.metallic = 0.7
	dark.roughness = 0.35
	body.material_override = dark
	add_child(body)
	var strip := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.72, 0.03, 0.05)
	strip.mesh = sm
	var em := StandardMaterial3D.new()
	em.emission_enabled = true
	em.emission = Color(0.2, 0.7, 1.0)
	em.emission_energy_multiplier = 6.0
	strip.material_override = em
	strip.position = Vector3(0, -0.05, 0.33)
	add_child(strip)
	for c: Vector2 in [Vector2(0.55, 0.55), Vector2(-0.55, 0.55), Vector2(0.55, -0.55), Vector2(-0.55, -0.55)]:
		var arm := MeshInstance3D.new()
		var am := BoxMesh.new()
		am.size = Vector3(0.06, 0.05, 0.75)
		arm.mesh = am
		arm.material_override = dark
		arm.position = Vector3(c.x * 0.5, 0, c.y * 0.5)
		arm.rotation.y = atan2(c.x, c.y)
		add_child(arm)
		var rotor := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.28
		cm.bottom_radius = 0.28
		cm.height = 0.01
		rotor.mesh = cm
		var rm := StandardMaterial3D.new()
		rm.albedo_color = Color(0.1, 0.1, 0.1, 0.35)
		rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rotor.material_override = rm
		rotor.position = Vector3(c.x, 0.1, c.y)
		add_child(rotor)
		_rotors.append(rotor)
	_light = SpotLight3D.new()
	_light.spot_angle = BEAM_ANGLE
	_light.spot_range = BEAM_RANGE
	_light.light_energy = 22.0
	_light.light_color = Color(0.85, 0.92, 1.0)
	_light.light_volumetric_fog_energy = 5.0
	_light.shadow_enabled = true
	_light.position = Vector3(0, -0.15, 0)
	add_child(_light)
	_strobe_r = _strobe(Color(1, 0.05, 0.05), Vector3(0.36, 0, 0))
	_strobe_b = _strobe(Color(0.1, 0.25, 1), Vector3(-0.36, 0, 0))


func _strobe(col: Color, at: Vector3) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.omni_range = 7.0
	l.light_energy = 0.0
	l.position = at
	add_child(l)
	return l


## Lumo's hack: the searchlight dies and the drone climbs away to reboot.
func hack() -> String:
	_blind = 12.0
	return "Drone blinded for 12 seconds"


func hack_label() -> String:
	return "drone"


func leave() -> void:
	_leaving = true


func _process(dt: float) -> void:
	_t += dt
	for r in _rotors:
		r.rotation.y += dt * 60.0
	var flash := fmod(_t, 0.5) < 0.12
	_strobe_r.light_energy = 3.0 if flash else 0.0
	_strobe_b.light_energy = 3.0 if (fmod(_t + 0.25, 0.5) < 0.12) else 0.0
	if _leaving:
		global_position += Vector3(0, 10.0 * dt, 0)
		_light.visible = false
		if global_position.y > 120.0:
			queue_free()
		return
	_blind = maxf(0.0, _blind - dt)
	_light.visible = _blind <= 0.0
	var tgt := Heat.target()
	var goal: Vector3
	if _blind > 0.0:
		goal = global_position + Vector3(0, 4.0, 0)
		_aim = global_position + Vector3(0, -10, 0)
	elif Heat.stars > 0 and Heat.unseen_time < 1.5 and tgt:
		# Chase: hold station above and a little behind the player, beam on them.
		goal = tgt.global_position + Vector3(cos(_orbit) * 8.0, CRUISE_HEIGHT, sin(_orbit) * 8.0)
		_aim = tgt.global_position
	else:
		# Search: circle the last sighting, sweeping the beam over the streets.
		_orbit += dt * 0.25
		var c := Heat.last_seen
		goal = c + Vector3(cos(_orbit) * 28.0, CRUISE_HEIGHT, sin(_orbit) * 28.0)
		_aim = c + Vector3(sin(_t * 0.7) * 22.0, 0, cos(_t * 0.53) * 22.0)
	var step := goal - global_position
	global_position += step.limit_length(SPEED * dt)
	rotation.z = clampf(-step.x * 0.02, -0.25, 0.25)
	rotation.x = clampf(step.z * 0.02, -0.25, 0.25)
	if _light.visible:
		var dir := (_aim - _light.global_position).normalized()
		if dir.length() > 0.5:
			_light.global_basis = Basis.looking_at(dir, Vector3.RIGHT if absf(dir.y) > 0.98 else Vector3.UP)
		if tgt and _sees(tgt):
			Heat.sighting(tgt.global_position)


func _sees(tgt: Node3D) -> bool:
	var to := tgt.global_position + Vector3(0, 0.4, 0) - _light.global_position
	var dist := to.length()
	var reach := BEAM_RANGE * (0.5 if Heat.is_dark(tgt.global_position) else 1.0)
	if dist > reach:
		return false
	var fwd := -_light.global_basis.z
	var in_beam := rad_to_deg(fwd.angle_to(to)) < BEAM_ANGLE * 1.1
	var close := Vector2(to.x, to.z).length() < 6.0 and not Heat.is_dark(tgt.global_position)
	if not (in_beam or close):
		return false
	var q := PhysicsRayQueryParameters3D.create(_light.global_position, tgt.global_position + Vector3(0, 0.4, 0))
	if tgt is CollisionObject3D:
		var ex: Array[RID] = [(tgt as CollisionObject3D).get_rid()]
		q.exclude = ex
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty()
