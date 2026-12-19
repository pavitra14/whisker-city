class_name MotorSound
extends Node3D
## A looping sound on a moving thing (car motor and tyres, police siren, drone rotors). Pitch and volume follow
## the parent's speed; `always` keeps it audible at rest (a siren, a hovering drone).

@export var file := "ev_loop.ogg"
@export var base_db := -6.0
@export var pitch_min := 0.6
@export var pitch_max := 2.4
@export var speed_full := 30.0 ## m/s at which pitch and volume reach their top
@export var always := false
@export var idle := 0.25 ## volume at rest (0 for an electric motor, which is silent standing still)
@export var max_distance := 70.0

var player: AudioStreamPlayer3D
var on := true
var _last := Vector3.ZERO


func _ready() -> void:
	Soundscape.ensure_buses()
	player = AudioStreamPlayer3D.new()
	player.stream = Soundscape.loop(file)
	player.bus = "SFX"
	player.max_distance = max_distance
	player.unit_size = 6.0
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.volume_db = -80.0
	add_child(player)
	player.play()
	_last = global_position


func _process(dt: float) -> void:
	if dt <= 0.0:
		return
	var p := global_position
	var speed := p.distance_to(_last) / dt
	_last = p
	var x := clampf(speed / speed_full, 0.0, 1.0)
	player.pitch_scale = lerpf(pitch_min, pitch_max, x) if not always else lerpf(1.0, 1.15, x)
	var vol := 0.0 if not on else (1.0 if always else clampf(idle + x, 0.0, 1.0))
	var target := base_db + linear_to_db(maxf(vol, 0.0001))
	player.volume_db = lerpf(player.volume_db, target, clampf(dt * 6.0, 0.0, 1.0))
