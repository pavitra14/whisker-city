extends Node
## The wanted level ("heat") and the Omnicanis response to it. Stars rise when the police see the player or
## a crime is reported, and fall one at a time after the player has stayed unseen long enough. Units are
## spawned and recalled to match: searchlight drones from the start, patrol cars from two stars.

const MAX_STARS := 5

var stars := 0
var searching := false
var last_seen := Vector3.ZERO
var unseen_time := 0.0
## Returns the thing the police are after: Tim Tim on foot, or the car he is driving.
var target_fn := Callable()
var roads: RoadBuilder
var city: CityBuilder
var _drones: Array[Node3D] = []
var _cars: Array[Node3D] = []
var _dark: Array[Dictionary] = [] # {pos, radius, until}
var _rng := RandomNumberGenerator.new()


func setup(target: Callable, r: RoadBuilder, c: CityBuilder) -> void:
	target_fn = target
	roads = r
	city = c


func target() -> Node3D:
	return target_fn.call() if target_fn.is_valid() else null


func target_pos() -> Vector3:
	var t := target()
	return t.global_position if t else last_seen


## Start a search around the player's area without a star (the story uses this).
func alert() -> void:
	searching = true
	last_seen = target_pos() + Vector3(_rng.randf_range(-30, 30), 0, _rng.randf_range(-30, 30))
	_balance()


## A police unit can see the player.
func sighting(at: Vector3) -> void:
	last_seen = at
	unseen_time = 0.0
	if stars == 0:
		set_stars(1)


func report_crime(at: Vector3, add := 1) -> void:
	last_seen = at
	unseen_time = 0.0
	set_stars(mini(MAX_STARS, stars + add))


func set_stars(s: int) -> void:
	s = clampi(s, 0, MAX_STARS)
	if s == stars:
		return
	stars = s
	if stars == 0:
		searching = false
	Events.wanted_changed.emit(stars)
	_balance()


## How long the player must stay unseen to lose one star.
func cool_time() -> float:
	return 9.0 + 4.0 * stars


func add_dark_zone(pos: Vector3, radius: float, seconds: float) -> void:
	_dark.append({"pos": pos, "radius": radius, "until": Time.get_ticks_msec() / 1000.0 + seconds})


## Inside a blacked-out area the drones' cameras see far less.
func is_dark(at: Vector3) -> bool:
	for z in _dark:
		if (z.pos as Vector3).distance_to(at) < float(z.radius):
			return true
	return false


func _process(dt: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	_dark = _dark.filter(func(z: Dictionary) -> bool: return float(z.until) > now)
	if stars > 0:
		unseen_time += dt
		if unseen_time > cool_time():
			unseen_time = 0.0
			set_stars(stars - 1)
			if stars > 0:
				Events.toast.emit("The search is cooling off")


func _balance() -> void:
	var scene := get_tree().current_scene
	if not scene or not city:
		return
	var want_drones := 0 if (stars == 0 and not searching) else clampi(stars + 1, 2, 5)
	var want_cars := clampi(stars - 1, 0, 3)
	_drones = _drones.filter(func(d: Node3D) -> bool: return is_instance_valid(d))
	_cars = _cars.filter(func(c: Node3D) -> bool: return is_instance_valid(c))
	while _drones.size() < want_drones:
		var d := OmniDrone.new()
		scene.add_child(d)
		var a := _rng.randf() * TAU
		d.global_position = last_seen + Vector3(cos(a) * 110.0, 30.0, sin(a) * 110.0)
		_drones.append(d)
	while _drones.size() > want_drones:
		(_drones.pop_back() as OmniDrone).leave()
	while _cars.size() < want_cars:
		var c := _spawn_car()
		if not c:
			break
		_cars.append(c)
	while _cars.size() > want_cars:
		(_cars.pop_back() as PoliceCar).leave()
	if OS.is_debug_build() and OS.get_cmdline_user_args().has("heat_log"):
		print("Heat: %d stars, %d drones, %d patrol cars" % [stars, _drones.size(), _cars.size()])


## A patrol car on a real street 90-170 m from where the player was last seen, pointing along the street.
func _spawn_car() -> PoliceCar:
	if not roads or roads.lanes.is_empty():
		return null
	var scene := get_tree().current_scene
	for attempt in 40:
		var lane: Dictionary = roads.lanes[_rng.randi() % roads.lanes.size()]
		if float(lane.width) < 5.5:
			continue
		var pts: PackedVector2Array = lane.points
		var i := _rng.randi_range(1, pts.size() - 1)
		var p := pts[i - 1].lerp(pts[i], _rng.randf())
		var d := Vector2(last_seen.x, last_seen.z).distance_to(p)
		if d < 90.0 or d > 170.0:
			continue
		var car := PoliceCar.new()
		scene.add_child(car)
		car.global_position = Vector3(p.x, city.ground_height(p.x, p.y) + 0.6, p.y)
		var t := (pts[i] - pts[i - 1]).normalized()
		car.rotation.y = atan2(t.x, t.y)
		return car
	return null
