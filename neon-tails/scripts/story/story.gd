extends Node
## Runs the campaign from res://data/story/campaign.json.
## A mission is a list of steps. Each step waits for one thing (reach a place, finish a line of dialogue,
## lose the police, ...) and then the next step starts. Progress is saved after every mission.

const CAMPAIGN := "res://data/story/campaign.json"
const SAVE := "user://story.json"

var campaign: Dictionary = {}
var missions: Dictionary = {} ## id -> mission dictionary
var completed: Array[String] = []
var active_id := ""
var step_index := -1
var _wait := 0.0


func _ready() -> void:
	if FileAccess.file_exists(CAMPAIGN):
		campaign = JSON.parse_string(FileAccess.get_file_as_string(CAMPAIGN))
		for act: Dictionary in campaign.get("acts", []):
			for m: Dictionary in act.get("missions", []):
				missions[m.id] = m
	_load()
	Events.place_reached.connect(_on_place)
	Events.wanted_changed.connect(_on_wanted)


## The next mission the player can start, or "" when the story is finished.
func next_mission() -> String:
	for act: Dictionary in campaign.get("acts", []):
		for m: Dictionary in act.get("missions", []):
			if not completed.has(m.id):
				return m.id
	return ""


func start(id: String) -> void:
	if not missions.has(id):
		push_warning("No mission " + id)
		return
	active_id = id
	step_index = -1
	Events.mission_started.emit(id)
	_advance()


func current_step() -> Dictionary:
	if active_id == "" or step_index < 0:
		return {}
	var steps: Array = missions[active_id].steps
	return steps[step_index] if step_index < steps.size() else {}


func _advance() -> void:
	step_index += 1
	var steps: Array = missions[active_id].steps
	if step_index >= steps.size():
		_complete()
		return
	var s: Dictionary = steps[step_index]
	Events.objective_changed.emit(s.get("objective", ""))
	match s.type:
		"say":
			var who: String = s.who
			var secs := maxf(2.0, (s.text as String).length() * 0.055)
			Events.dialogue_line.emit(campaign.cast.get(who, {}).get("name", who), s.text, secs)
			_wait = secs
		"goto":
			var p: Array = s.at
			Events.objective_marker.emit(Vector3(p[0], p[1], p[2]))
		"wait":
			_wait = float(s.seconds)
		"alert":
			# The police start searching for the player without a star yet; a drone sighting gives the first.
			Heat.alert()
			_advance.call_deferred()
		_:
			pass # "lose_wanted", "reach_wanted" and others advance from their events


func _process(dt: float) -> void:
	if _wait > 0.0:
		_wait -= dt
		if _wait <= 0.0:
			_advance()


func _on_place(place: String) -> void:
	var s := current_step()
	if s.get("type", "") == "goto" and s.get("place", "") == place:
		Events.objective_marker.emit(Vector3.INF)
		_advance()


func _on_wanted(stars: int) -> void:
	var s := current_step()
	if s.get("type", "") == "lose_wanted" and stars == 0:
		_advance()
	elif s.get("type", "") == "reach_wanted" and stars >= int(s.get("stars", 1)):
		_advance()


func _complete() -> void:
	var id := active_id
	if not completed.has(id):
		completed.append(id)
	active_id = ""
	step_index = -1
	Events.objective_changed.emit("")
	Events.mission_completed.emit(id)
	_save()


func _save() -> void:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify({"version": 1, "completed": completed}))


func _load() -> void:
	if not FileAccess.file_exists(SAVE):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if data is Dictionary and int(data.get("version", 0)) == 1:
		for id in data.get("completed", []):
			if missions.has(id):
				completed.append(id)
