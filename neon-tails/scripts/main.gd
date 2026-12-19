extends Node3D
## Boots the game world. With command-line arguments after `--` it also works as a photo tool, used to make
## the screenshots for the visuals page:
##   godot --path neon-tails -- shot=/tmp/a.png cam=10,2,30 look=0,3,0 hour=22.5 rain=0.9 frames=40 fov=60

var city: CityBuilder
var atmo: Atmosphere
var life: StreetLife
var camera: Camera3D
var _args := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			_args[kv[0]] = kv[1]

	atmo = Atmosphere.new()
	atmo.quality = _args.get("quality", "high")
	atmo.hour = float(_args.get("hour", "22.5"))
	atmo.rain = float(_args.get("rain", "0.85"))
	add_child(atmo)

	city = CityBuilder.new()
	city.name = "City"
	city.slice_dir = _args.get("slice", "res://data/city/napier")
	add_child(city)
	city.build()

	camera = Camera3D.new()
	camera.fov = float(_args.get("fov", "62"))
	camera.far = 3000.0
	add_child(camera)
	var cam := _vec(_args.get("cam", "0,6,60"))
	var look := _vec(_args.get("look", "0,4,0"))
	if _args.get("ground", "1") == "1":
		cam.y += city.ground_height(cam.x, cam.z)
		look.y += city.ground_height(look.x, look.z)
	camera.position = cam
	camera.look_at(look)
	camera.make_current()
	atmo.follow = camera

	life = StreetLife.new()
	life.name = "StreetLife"
	add_child(life)
	life.populate(city, cam, float(_args.get("life_radius", "420")))
	var props := RoofProps.new()
	props.name = "RoofProps"
	add_child(props)
	props.populate(city)

	if _args.has("shot"):
		_take_shot.call_deferred()


func _take_shot() -> void:
	for i in int(_args.get("frames", "30")):
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png(_args["shot"])
	print("SHOT ", _args["shot"], " ", img.get_size())
	get_tree().quit()


func _vec(s: String) -> Vector3:
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))
