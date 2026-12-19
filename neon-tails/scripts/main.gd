extends Node3D
## Boots the game: the city slice, atmosphere, street life, Tim Tim, a car, the HUD and the story.
##
## Command-line arguments after `--` turn it into a photo tool (used for the visuals page):
##   shot=/tmp/a.png  save a screenshot after `frames` frames, then quit
##   cam=x,y,z look=x,y,z  free camera (heights are above the ground there); without cam, the game camera
##   hour=6.6 rain=0.45 fov=62 quality=high story=a1_parcel yaw=deg
##   clock=48 game seconds per real second (photo mode stops the clock unless clock= is given)

var city: CityBuilder
var roads: RoadBuilder
var atmo: Atmosphere
var life: StreetLife
var camera: Camera3D
var player: CatPlayer
var rig: CameraRig
var car: Car
var hud: Hud
var _args := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			_args[kv[0]] = kv[1]

	atmo = Atmosphere.new()
	# In a browser Godot runs its WebGL 2 renderer: no bounce light, screen-space reflections or volumetric fog.
	atmo.quality = _args.get("quality", "low" if OS.has_feature("web") else "high")
	# The day starts at a grey, drizzly dawn and the clock runs from there.
	atmo.hour = float(_args.get("hour", "6.6"))
	atmo.rain = float(_args.get("rain", "0.45"))
	atmo.time_scale = float(_args.get("clock", "0" if _args.has("shot") else "48"))
	add_child(atmo)
	var sound := Soundscape.new()
	sound.name = "Soundscape"
	add_child(sound)

	city = CityBuilder.new()
	city.name = "City"
	city.slice_dir = _args.get("slice", "res://data/city/wright_town")
	add_child(city)
	city.build()
	roads = RoadBuilder.new()
	roads.name = "Roads"
	add_child(roads)
	roads.build(city)
	var kit := StreetKit.new()
	kit.name = "StreetKit"
	add_child(kit)
	kit.prepare(city, roads)
	city.build_buildings(kit)
	kit.build()

	var places: Dictionary = Story.campaign.get("places", {})
	var spawn := Vector3(-206.0, 0.0, 270.0)
	if places.has("marrow_stall"):
		var at: Array = places.marrow_stall.at
		spawn = Vector3(at[0] + 2.0, 0.0, at[2] + 1.0)
	spawn.y = city.ground_height(spawn.x, spawn.z) + 0.3

	if _args.has("cam"):
		camera = Camera3D.new()
		camera.fov = float(_args.get("fov", "62"))
		camera.far = 3000.0
		add_child(camera)
		var cam := _vec(_args["cam"])
		var look := _vec(_args.get("look", "0,4,0"))
		cam.y += city.ground_height(cam.x, cam.z)
		look.y += city.ground_height(look.x, look.z)
		camera.position = cam
		camera.look_at(look)
		for key: String in ["car_at", "police_at"]:
			if not _args.has(key):
				continue
			# A car for screenshots: car_at=x,z,yaw_degrees (police_at for a patrol car)
			var c: PackedStringArray = String(_args[key]).split(",")
			var shot_car: Car = PoliceCar.new() if key == "police_at" else Car.new()
			shot_car.name = "ShotCar"
			shot_car.parked = true
			add_child(shot_car)
			var cx := float(c[0])
			var cz := float(c[1])
			# Placed at rest on the ground and frozen: photo frames are too slow for the physics to settle.
			shot_car.global_position = Vector3(cx, city.ground_height(cx, cz) + 0.1, cz)
			shot_car.freeze = true
			shot_car.rotation.y = deg_to_rad(float(c[2]))
		camera.make_current()
	else:
		player = CatPlayer.new()
		player.name = "TimTim"
		add_child(player)
		player.global_position = spawn
		rig = CameraRig.new()
		rig.target = player
		rig.yaw = deg_to_rad(float(_args.get("yaw", "-110")))
		add_child(rig)
		rig.global_position = spawn + Vector3(0, rig.height, 0)
		camera = rig.camera
		camera.make_current()
		hud = Hud.new()
		hud.player = player
		add_child(hud)
		car = Car.new()
		car.name = "Hatchback"
		add_child(car)
		# Park the car in the open lane ahead, pointing along it.
		var lane := Vector3(-185.0, 0.0, 280.0)
		if places.has("quiet_lane"):
			var q: Array = places.quiet_lane.at
			lane = Vector3(q[0], 0.0, q[2]).lerp(spawn, 0.45)
		car.global_position = Vector3(lane.x, city.ground_height(lane.x, lane.z) + 0.5, lane.z)
		car.rotation.y = atan2(lane.x - spawn.x, lane.z - spawn.z)
	atmo.follow = camera
	if player:
		Heat.setup(func() -> Node3D: return car if car and car.driver_inside else player, roads, city)
	else:
		# Photo mode: the police hunt a stand-in at the look point (heat=N, or searching with heat=0).
		var dummy := Marker3D.new()
		add_child(dummy)
		var lk := _vec(_args.get("look", "0,0,0"))
		dummy.global_position = Vector3(lk.x, city.ground_height(lk.x, lk.z) + 0.3, lk.z)
		Heat.setup(func() -> Node3D: return dummy, roads, city)

	life = StreetLife.new()
	life.kit = kit
	life.name = "StreetLife"
	add_child(life)
	life.populate(city, camera.global_position if _args.has("cam") else spawn, float(_args.get("life_radius", "420")))
	var props := RoofProps.new()
	props.name = "RoofProps"
	add_child(props)
	props.populate(city)
	_make_place_triggers(places)
	var lumo := Lumo.new()
	lumo.name = "Lumo"
	lumo.life = life
	add_child(lumo)
	if _args.has("heat"):
		Heat.last_seen = _vec(_args.get("look", "0,0,0"))
		Heat.last_seen.y = city.ground_height(Heat.last_seen.x, Heat.last_seen.z)
		if int(_args["heat"]) == 0:
			Heat.alert()
		else:
			Heat.report_crime(Heat.last_seen, int(_args["heat"]))

	if player:
		var first: String = _args.get("story", Story.next_mission())
		if first != "":
			get_tree().create_timer(0.5).timeout.connect(func() -> void: Story.start(first))
	if _args.has("shot"):
		_take_shot.call_deferred()


## Invisible trigger volumes for the story's named places.
func _make_place_triggers(places: Dictionary) -> void:
	for id: String in places:
		var p: Dictionary = places[id]
		var at: Array = p.at
		var area := Area3D.new()
		area.name = "Place_" + id
		var shape := SphereShape3D.new()
		shape.radius = float(p.get("radius", 4.0))
		var cs := CollisionShape3D.new()
		cs.shape = shape
		area.add_child(cs)
		add_child(area)
		area.global_position = Vector3(at[0], city.ground_height(at[0], at[2]) + 1.0, at[2])
		area.body_entered.connect(func(body: Node3D) -> void:
			if body == player:
				Events.place_reached.emit(id))


func _unhandled_input(event: InputEvent) -> void:
	if not player or not car:
		return
	if event.is_action_pressed("enter_vehicle"):
		if car.driver_inside:
			car.driver_inside = false
			player.global_position = car.global_position - car.global_basis.x * 1.6 + Vector3(0, 0.5, 0)
			player.visible = true
			player.process_mode = Node.PROCESS_MODE_INHERIT
			rig.target = player
			rig.set_distance(2.2)
		elif player.global_position.distance_to(car.global_position) < 3.5:
			car.driver_inside = true
			player.visible = false
			player.process_mode = Node.PROCESS_MODE_DISABLED
			rig.target = car
			rig.set_distance(6.5)
	elif event.is_action_pressed("horn") and car.driver_inside:
		Events.sound.emit("horn")
	elif event.is_action_pressed("skip_hour"):
		atmo.advance(1.0)
	elif event.is_action_pressed("pause"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _process(_dt: float) -> void:
	if _args.has("car_log") and Engine.get_process_frames() % 60 == 0:
		for c in find_children("ShotCar", "VehicleBody3D", true, false):
			var car := c as Car
			var g := city.ground_height(car.global_position.x, car.global_position.z)
			var contacts := []
			for w in car.find_children("*", "VehicleWheel3D", false, false):
				contacts.append((w as VehicleWheel3D).is_in_contact())
			print("car y-ground=%.2f vel=%.2f contacts=%s rot=%s" % [car.global_position.y - g, car.linear_velocity.length(), contacts, car.rotation_degrees.snapped(Vector3.ONE)])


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
