class_name Hud
extends CanvasLayer
## On-screen information: story subtitles with the speaker's name, the current objective, stamina and the
## wanted level. Kept sparse, so the city carries the picture.

var _subtitle: RichTextLabel
var _objective: Label
var _stars: Label
var _stamina: ProgressBar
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

	_stars = Label.new()
	_stars.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_stars.offset_left = -300
	_stars.offset_top = 36
	_stars.offset_right = -48
	_stars.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stars.add_theme_font_size_override("font_size", 34)
	_stars.add_theme_color_override("font_color", Color(1.0, 0.3, 0.45))
	add_child(_stars)

	_stamina = ProgressBar.new()
	_stamina.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_stamina.offset_left = 48
	_stamina.offset_top = -60
	_stamina.offset_right = 268
	_stamina.offset_bottom = -50
	_stamina.max_value = 1.0
	_stamina.show_percentage = false
	add_child(_stamina)

	Events.dialogue_line.connect(_on_line)
	Events.objective_changed.connect(func(t: String) -> void: _objective.text = t)
	Events.wanted_changed.connect(func(s: int) -> void: _stars.text = "★".repeat(s) + "☆".repeat(5 - s))
	_stars.text = "☆☆☆☆☆"


func _on_line(who: String, text: String, seconds: float) -> void:
	_subtitle.text = "[center][b][color=#ffb347]%s[/color][/b]  %s[/center]" % [who, text]
	_sub_time = seconds


func _process(dt: float) -> void:
	if _sub_time > 0.0:
		_sub_time -= dt
		if _sub_time <= 0.0:
			_subtitle.text = ""
	if player:
		_stamina.value = player.stamina
		_stamina.visible = player.stamina < 0.999
