class_name Hud
extends CanvasLayer
## On-screen information: story subtitles with the speaker's name, the current objective, stamina and the
## wanted level. Kept sparse, so the city carries the picture.

var _subtitle: RichTextLabel
var _objective: Label
var _stars: StarMeter
var _clock: Label
var _stamina: ProgressBar
var _lumo: ProgressBar
var _toast: Label
var _toast_time := 0.0
var _sub_time := 0.0
var player: CatPlayer


func _ready() -> void:
	var font_col := Color(0.95, 0.95, 0.97)
	_subtitle = RichTextLabel.new()
	_subtitle.bbcode_enabled = true
	_subtitle.fit_content = true
	_subtitle.add_theme_font_size_override("normal_font_size", 30)
	_subtitle.add_theme_font_size_override("bold_font_size", 30)
	_subtitle.add_theme_color_override("default_color", font_col)
	_subtitle.add_theme_constant_override("outline_size", 8)
	_subtitle.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_subtitle.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_subtitle.offset_left = -700
	_subtitle.offset_right = 700
	_subtitle.offset_top = -170
	_subtitle.offset_bottom = -90
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_subtitle)

	_objective = Label.new()
	_objective.position = Vector2(48, 40)
	_objective.add_theme_font_size_override("font_size", 24)
	_objective.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
	_objective.add_theme_constant_override("outline_size", 6)
	_objective.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	add_child(_objective)

	# Wanted level: five drawn stars (the web build's font has no star character, so it showed boxes).
	_stars = StarMeter.new()
	_stars.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_stars.offset_left = -250
	_stars.offset_top = 36
	_stars.offset_right = -48
	_stars.offset_bottom = 76
	add_child(_stars)

	# The clock, under the stars.
	_clock = Label.new()
	_clock.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_clock.offset_left = -300
	_clock.offset_top = 82
	_clock.offset_right = -48
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_clock.add_theme_font_size_override("font_size", 20)
	_clock.add_theme_color_override("font_color", Color(0.85, 0.9, 0.95, 0.9))
	_clock.add_theme_constant_override("outline_size", 5)
	_clock.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	add_child(_clock)

	_stamina = ProgressBar.new()
	_stamina.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_stamina.offset_left = 48
	_stamina.offset_top = -60
	_stamina.offset_right = 268
	_stamina.offset_bottom = -50
	_stamina.max_value = 1.0
	_stamina.show_percentage = false
	add_child(_stamina)

	# Lumo's charge: a thin cyan bar under the stamina bar, with his name.
	_lumo = ProgressBar.new()
	_lumo.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_lumo.offset_left = 48
	_lumo.offset_top = -38
	_lumo.offset_right = 268
	_lumo.offset_bottom = -30
	_lumo.max_value = 1.0
	_lumo.value = 1.0
	_lumo.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.25, 0.9, 1.0)
	_lumo.add_theme_stylebox_override("fill", fill)
	add_child(_lumo)
	var tag := Label.new()
	tag.text = "LUMO  [T]"
	tag.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	tag.offset_left = 276
	tag.offset_top = -46
	tag.add_theme_font_size_override("font_size", 16)
	tag.add_theme_color_override("font_color", Color(0.6, 0.95, 1.0))
	add_child(tag)
	_toast = Label.new()
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.offset_left = -500
	_toast.offset_right = 500
	_toast.offset_top = 110
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_font_size_override("font_size", 24)
	_toast.add_theme_color_override("font_color", Color(0.6, 0.95, 1.0))
	_toast.add_theme_constant_override("outline_size", 6)
	_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	add_child(_toast)
	Events.lumo_energy.connect(func(v: float) -> void: _lumo.value = v)
	Events.toast.connect(func(t: String) -> void:
		_toast.text = t
		_toast_time = 3.0)
	Events.dialogue_line.connect(_on_line)
	Events.objective_changed.connect(func(t: String) -> void: _objective.text = t)
	Events.wanted_changed.connect(func(s: int) -> void:
		_stars.stars = s
		_stars.queue_redraw())
	Events.time_changed.connect(func(h: float, _night: float) -> void:
		var hh := int(h)
		var mm := int((h - hh) * 60.0)
		_clock.text = "%02d:%02d  %s" % [hh, mm, _part_of_day(h)])


static func _part_of_day(h: float) -> String:
	if h < 5.0 or h >= 20.0:
		return "night"
	if h < 7.0:
		return "dawn"
	if h < 12.0:
		return "morning"
	if h < 17.0:
		return "afternoon"
	return "evening"


func _on_line(who: String, text: String, seconds: float) -> void:
	_subtitle.text = "[center][b][color=#ffb347]%s[/color][/b]  %s[/center]" % [who, text]
	_sub_time = seconds


func _process(dt: float) -> void:
	if _sub_time > 0.0:
		_sub_time -= dt
		if _sub_time <= 0.0:
			_subtitle.text = ""
	if _toast_time > 0.0:
		_toast_time -= dt
		if _toast_time <= 0.0:
			_toast.text = ""
	if player:
		_stamina.value = player.stamina
		_stamina.visible = player.stamina < 0.999


## Five outlined stars, filled up to the wanted level.
class StarMeter extends Control:
	var stars := 0

	func _draw() -> void:
		var r := 15.0
		var gap := 40.0
		for i in 5:
			var c := Vector2(size.x - r - (4 - i) * gap, size.y * 0.5)
			var pts := PackedVector2Array()
			for k in 10:
				var a := -PI * 0.5 + k * PI / 5.0
				pts.append(c + Vector2(cos(a), sin(a)) * (r if k % 2 == 0 else r * 0.45))
			if i < stars:
				draw_colored_polygon(pts, Color(1.0, 0.3, 0.45))
			pts.append(pts[0])
			draw_polyline(pts, Color(0, 0, 0, 0.6), 4.0, true)
			draw_polyline(pts, Color(1.0, 0.3, 0.45, 0.95 if i < stars else 0.55), 2.0, true)
