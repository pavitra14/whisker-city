extends Node
## Registers every input action in code, so the bindings live in one readable place.

const KEYS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"sprint": [KEY_SHIFT],
	"jump": [KEY_SPACE],
	"interact": [KEY_E],
	"enter_vehicle": [KEY_F],
	"hack": [KEY_T],
	"handbrake": [KEY_SPACE],
	"pause": [KEY_ESCAPE],
	"photo_mode": [KEY_F12],
	"skip_hour": [KEY_N],
	"music": [KEY_M],
	"horn": [KEY_H],
}

const PADS := {
	"jump": JOY_BUTTON_A,
	"interact": JOY_BUTTON_X,
	"enter_vehicle": JOY_BUTTON_Y,
	"hack": JOY_BUTTON_RIGHT_SHOULDER,
	"pause": JOY_BUTTON_START,
}


func _ready() -> void:
	for action: String in KEYS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key: Key in KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
	for action: String in PADS:
		var jb := InputEventJoypadButton.new()
		jb.button_index = PADS[action]
		InputMap.action_add_event(action, jb)
