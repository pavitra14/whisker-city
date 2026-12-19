class_name Atmosphere
extends Node3D
## Sky, sun and moon, fog, rain and the camera "film" (tone mapping, bloom, reflections, bounce light).
## Time of day is in hours (0-24) and runs as a clock: a full day takes 30 real minutes by default.
## Jabalpur sits at 23.17 N, so the sun path uses that latitude.
##
## Cyberpunk by day too: the sky is a smog haze (teal above, sodium-amber at the horizon) instead of a clean
## blue, and the neon signs and holograms stay lit all day.

const LATITUDE_DEG := 23.17

@export_range(0.0, 24.0) var hour := 6.6
@export_range(0.0, 1.0) var rain := 0.45
@export_enum("low", "medium", "high") var quality := "high"
## Game seconds per real second. 48 means one game hour every 75 seconds. 0 stops the clock.
@export var time_scale := 48.0

var env: Environment
## 1 at night, 0 by day; read by systems that place lights (the shader global can't be read back at runtime).
static var night_amount := 1.0
static var clock_hour := 6.6

var sun: DirectionalLight3D
var moon: DirectionalLight3D
var sky_mat: ProceduralSkyMaterial
var rain_fx: GPUParticles3D
var follow: Node3D ## rain follows this node (normally the camera)
var _since_apply := 0.0

# Sky colours through the day: [top, horizon] keyed by phase.
const NIGHT_TOP := Color(0.03, 0.03, 0.06)
const NIGHT_HOR := Color(0.36, 0.17, 0.24)
const DAWN_TOP := Color(0.2, 0.24, 0.33)
const DAWN_HOR := Color(0.78, 0.5, 0.45)
const DAY_TOP := Color(0.38, 0.47, 0.52)
const DAY_HOR := Color(0.82, 0.74, 0.62)
const DUSK_TOP := Color(0.22, 0.16, 0.3)
const DUSK_HOR := Color(0.95, 0.42, 0.3)


func _ready() -> void:
	env = Environment.new()
	sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	var low := quality == "low"
	# The browser renderer reads sky light poorly in shadow; a plain ambient colour keeps shadows readable.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR if low else Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 0.9
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.set_glow_level(1, 0.6)
	env.set_glow_level(3, 1.0)
	env.set_glow_level(5, 0.8)
	var high := quality == "high"
	env.ssr_enabled = not low
	env.ssr_max_steps = 96 if high else 48
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 2.0
	env.ssao_enabled = not low
	env.ssao_intensity = 1.6
	env.ssil_enabled = high
	env.sdfgi_enabled = high
	env.sdfgi_use_occlusion = true
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.4
	env.volumetric_fog_enabled = not low
	env.volumetric_fog_length = 160.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_gi_inject = 1.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.adjustment_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	var cam_attr := CameraAttributesPractical.new()
	cam_attr.auto_exposure_enabled = false
	we.camera_attributes = cam_attr
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 220.0
	sun.light_angular_distance = 0.5
	add_child(sun)
	moon = DirectionalLight3D.new()
	moon.name = "Moon"
	# A moon shadow under monsoon cloud reads as a black hole on the browser renderer; the city lights carry the night.
	moon.shadow_enabled = not low
	moon.directional_shadow_max_distance = 120.0
	moon.light_color = Color(0.6, 0.7, 1.0)
	add_child(moon)

	_make_rain()
	clock_hour = hour
	apply()


func _process(dt: float) -> void:
	if follow and rain_fx:
		rain_fx.global_position = follow.global_position + Vector3(0, 18, 0)
	if time_scale <= 0.0:
		return
	hour = fposmod(hour + dt * time_scale / 3600.0, 24.0)
	_since_apply += dt
	if _since_apply >= 0.25:
		_since_apply = 0.0
		apply()


## Jump the clock forward (the N key skips an hour).
func advance(hours: float) -> void:
	hour = fposmod(hour + hours, 24.0)
	apply()


## Push hour and rain into the sky, lights, fog and the shared shader globals.
func apply() -> void:
	clock_hour = hour
	var day := _sun_height(hour) # -1..1
	var dayness := clampf(day * 3.0 + 0.3, 0.0, 1.0)
	# Twilight: strongest when the sun is at the horizon.
	var twilight := clampf(1.0 - absf(day - 0.03) * 4.0, 0.0, 1.0)
	var morning := hour < 12.0
	RenderingServer.global_shader_parameter_set("night", 1.0 - dayness)
	night_amount = 1.0 - dayness
	RenderingServer.global_shader_parameter_set("wetness", clampf(rain * 1.1, 0.0, 1.0))

	# Sun: rises in the east (+x), sets west, tilted south for 23 N in winter.
	var az := (hour - 6.0) / 12.0 * PI
	sun.rotation = Vector3(-asin(clampf(maxf(day, 0.02), -1.0, 1.0)), -az + PI * 0.5, 0.0)
	sun.visible = day > -0.08
	# Haze and cloud soften the sun; at dawn it is a low, weak, rose-gold light.
	sun.light_energy = lerpf(0.0, 2.0, dayness) * lerpf(1.0, 0.45, rain) + twilight * 0.35
	sun.light_color = Color(1.0, 0.55, 0.38).lerp(Color(1.0, 0.93, 0.84), clampf(day * 3.0, 0.0, 1.0))
	moon.visible = dayness < 0.6
	moon.rotation = Vector3(deg_to_rad(-42.0), deg_to_rad(35.0), 0.0)
	moon.light_energy = 0.3 * (1.0 - dayness)

	# Sky: night smog lit from below, then dawn or dusk, then the hazy smog day.
	var top := NIGHT_TOP.lerp(DAY_TOP, dayness)
	var hor := NIGHT_HOR.lerp(DAY_HOR, dayness)
	var tw_top := DAWN_TOP if morning else DUSK_TOP
	var tw_hor := DAWN_HOR if morning else DUSK_HOR
	top = top.lerp(tw_top, twilight * 0.8)
	hor = hor.lerp(tw_hor, twilight * 0.85)
	# Rain greys everything out a little.
	var grey := Color(0.5, 0.52, 0.55) * lerpf(0.25, 1.0, dayness)
	top = top.lerp(grey * 0.8, rain * 0.3)
	hor = hor.lerp(grey, rain * 0.25)
	sky_mat.sky_top_color = top
	sky_mat.sky_horizon_color = hor
	sky_mat.ground_horizon_color = hor
	sky_mat.ground_bottom_color = hor * 0.25
	sky_mat.sun_angle_max = 20.0
	sky_mat.sky_energy_multiplier = 1.0

	if quality == "low":
		# Browser renderer: no bounce light or volumetric fog, so a generous ambient from the sky colours.
		# By day the shade takes a cool teal from the smog, against warm sunlight: the cyberpunk split.
		env.ambient_light_color = top.lerp(hor, 0.55).lerp(Color(0.45, 0.62, 0.66), dayness * 0.35)
		env.ambient_light_energy = lerpf(1.6, 0.95, dayness) + twilight * 0.35
		env.tonemap_exposure = lerpf(1.45, 1.0, dayness)
	else:
		env.ambient_light_energy = lerpf(0.55, 1.6, dayness) + twilight * 0.25
		env.ambient_light_sky_contribution = 1.0
		env.tonemap_exposure = lerpf(1.15, 1.0, dayness)

	env.fog_light_color = hor
	# Smog: thicker at dawn and in rain, always a little.
	env.fog_density = lerpf(0.0011, 0.0006, dayness) + rain * 0.0008 + twilight * 0.0006
	env.fog_sky_affect = 0.4
	env.volumetric_fog_density = 0.004 + rain * 0.006 + twilight * 0.004
	env.volumetric_fog_albedo = Color(0.78, 0.78, 0.84)
	env.volumetric_fog_emission = Color(0.012, 0.005, 0.009) * (1.0 - dayness)
	env.volumetric_fog_emission_energy = 1.0
	# Grade: a teal-and-amber split by day, magenta-leaning by night.
	env.adjustment_saturation = lerpf(1.15, 1.18, dayness)
	env.adjustment_contrast = lerpf(1.05, 1.12, dayness)
	env.adjustment_brightness = 1.0

	if rain_fx:
		rain_fx.emitting = rain > 0.02
		rain_fx.amount_ratio = rain
	Events.rain_changed.emit(rain)
	Events.time_changed.emit(hour, night_amount)


func _sun_height(h: float) -> float:
	# Elevation of the sun as sin(altitude), rough but true to the latitude.
	var lat := deg_to_rad(LATITUDE_DEG)
	var decl := deg_to_rad(-23.0) # December
	var ha := (h - 12.0) / 12.0 * PI
	return sin(lat) * sin(decl) + cos(lat) * cos(decl) * cos(ha)


func _make_rain() -> void:
	rain_fx = GPUParticles3D.new()
	rain_fx.name = "Rain"
	rain_fx.amount = 24000 if quality == "high" else 9000
	rain_fx.lifetime = 1.6
	rain_fx.preprocess = 1.6
	rain_fx.visibility_aabb = AABB(Vector3(-40, -30, -40), Vector3(80, 60, 80))
	rain_fx.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(35, 2, 35)
	pm.direction = Vector3(0.08, -1, 0.04)
	pm.spread = 2.0
	pm.initial_velocity_min = 17.0
	pm.initial_velocity_max = 22.0
	pm.gravity = Vector3(0, -9.8, 0)
	pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	rain_fx.process_material = pm
	var streak := QuadMesh.new()
	streak.size = Vector2(0.012, 0.7)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.7, 0.75, 0.9, 0.09)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.billboard_keep_scale = true
	streak.material = mat
	rain_fx.draw_pass_1 = streak
	rain_fx.position = Vector3(0, 22, 0)
	add_child(rain_fx)
