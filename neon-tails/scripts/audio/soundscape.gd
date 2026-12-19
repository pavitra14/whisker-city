class_name Soundscape
extends Node
## Everything you hear that isn't attached to a moving thing: rain, the city (busy by day, humming and
## crickets by night), thunder in heavy rain, the music and short cues for the HUD and Lumo.
## Sounds are made by tools/make_audio.py; nothing is recorded or licensed.

const A := "res://assets/audio/"

var _rain: AudioStreamPlayer
var _day: AudioStreamPlayer
var _night: AudioStreamPlayer
var _music: AudioStreamPlayer
var _cues := {}
var _rain_amount := 0.45
var _night_amount := 1.0
var _thunder_in := 30.0
var music_on := true


static func ensure_buses() -> void:
	for name: String in ["Music", "Ambience", "SFX"]:
		if AudioServer.get_bus_index(name) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, name)
			AudioServer.set_bus_send(i, "Master")
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), -9.0)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Ambience"), -4.0)


static func loop(file: String) -> AudioStream:
	var s: AudioStream = load(A + file)
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	return s


func _ready() -> void:
	ensure_buses()
	_rain = _player("rain_loop.ogg", "Ambience")
	_day = _player("city_day_loop.ogg", "Ambience")
	_night = _player("city_night_loop.ogg", "Ambience")
	_music = _player("music_bazaar.ogg", "Music")
	for cue: String in ["blip", "chime", "hack", "thunder", "horn"]:
		var p := AudioStreamPlayer.new()
		p.stream = load(A + cue + ".ogg")
		p.bus = "SFX"
		add_child(p)
		_cues[cue] = p
	Events.rain_changed.connect(func(r: float) -> void: _rain_amount = r)
	Events.time_changed.connect(func(_h: float, n: float) -> void: _night_amount = n)
	Events.sound.connect(play)
	Events.toast.connect(func(_t: String) -> void: play("blip"))
	Events.objective_changed.connect(func(t: String) -> void:
		if t != "":
			play("chime"))
	_mix(1.0)


func _player(file: String, bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = loop(file)
	p.bus = bus
	p.volume_db = -80.0
	add_child(p)
	p.play()
	return p


func play(cue: String) -> void:
	var p: AudioStreamPlayer = _cues.get(cue)
	if p:
		p.pitch_scale = randf_range(0.97, 1.03)
		p.play()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("music"):
		music_on = not music_on
		Events.toast.emit("Music on" if music_on else "Music off")


func _process(dt: float) -> void:
	_mix(dt)
	if _rain_amount > 0.6:
		_thunder_in -= dt
		if _thunder_in <= 0.0:
			_thunder_in = randf_range(35.0, 110.0)
			var t: AudioStreamPlayer = _cues.thunder
			t.volume_db = randf_range(-8.0, 0.0)
			t.pitch_scale = randf_range(0.85, 1.1)
			t.play()


## Fade the loops toward their targets (linear amplitude, so crossfades stay even).
func _mix(dt: float) -> void:
	var k := clampf(dt * 0.6, 0.0, 1.0)
	_fade(_rain, clampf(_rain_amount * 1.1, 0.0, 1.0), k)
	_fade(_day, 1.0 - _night_amount * 0.8, k)
	_fade(_night, _night_amount * 0.9, k)
	_fade(_music, 1.0 if music_on else 0.0, k)


func _fade(p: AudioStreamPlayer, target: float, k: float) -> void:
	var cur := db_to_linear(p.volume_db)
	var v := lerpf(cur, target, k)
	p.volume_db = linear_to_db(maxf(v, 0.0001))
