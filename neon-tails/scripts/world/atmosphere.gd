class_name Atmosphere
extends Node3D
## Sky, sun and moon, fog, rain and the camera "film" (tone mapping, bloom, reflections, bounce light).
## Time of day is in hours (0-24). Jabalpur sits at 23.17 N, so the sun path uses that latitude.

const LATITUDE_DEG := 23.17

@export_range(0.0, 24.0) var hour := 22.5
@export_range(0.0, 1.0) var rain := 0.85
@export_enum("low", "medium", "high") var quality := "high"

var env: Environment
## 1 at night, 0 by day; read by systems that place lights (the shader global can't be read back at runtime).
static var night_amount := 1.0

var sun: DirectionalLight3D
var moon: DirectionalLight3D
var sky_mat: ProceduralSkyMaterial
var rain_fx: GPUParticles3D
var follow: Node3D ## rain follows this node (normally the camera)


func _ready() -> void:
	env = Environment.new()
	sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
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
	env.ssr_enabled = quality != "low"
	env.ssr_max_steps = 96 if high else 48
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 2.0
	env.ssao_enabled = quality != "low"
	env.ssao_intensity = 1.6
	env.ssil_enabled = high
	env.sdfgi_enabled = high
	env.sdfgi_use_occlusion = true
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.4
	env.volumetric_fog_enabled = quality != "low"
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
	cam_attr.auto_exposure_scale = 0.45
	cam_attr.auto_exposure_min_sensitivity = 60.0
	cam_attr.auto_exposure_max_sensitivity = 1600.0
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
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 120.0
	moon.light_color = Color(0.55, 0.65, 1.0)
	add_child(moon)

	_make_rain()
	apply()


## Push hour and rain into the sky, lights, fog and the shared shader globals.
func apply() -> void:
	var day := _sun_height(hour) # -1..1
	var dayness := clampf(day * 3.0 + 0.3, 0.0, 1.0)
	var dusk := clampf(1.0 - absf(day) * 6.0, 0.0, 1.0)
	RenderingServer.global_shader_parameter_set("night", 1.0 - dayness)
	night_amount = 1.0 - dayness
	RenderingServer.global_shader_parameter_set("wetness", clampf(rain * 1.1, 0.0, 1.0))

	# Sun: rises in the east (+x), sets west, tilted south for 23 N in winter.
	var az := (hour - 6.0) / 12.0 * PI
	sun.rotation = Vector3(-asin(clampf(day, -1.0, 1.0)), -az + PI * 0.5, 0.0)
	sun.visible = day > -0.05
	sun.light_energy = lerpf(0.0, 2.2, dayness) * lerpf(1.0, 0.35, rain)
	sun.light_color = Color(1.0, 0.6, 0.35).lerp(Color(1.0, 0.96, 0.9), clampf(day * 4.0, 0.0, 1.0))
	moon.visible = dayness < 0.5
	moon.rotation = Vector3(deg_to_rad(-42.0), deg_to_rad(35.0), 0.0)
	moon.light_energy = 0.12 * (1.0 - dayness)

	# Night sky: low monsoon cloud lit from below by the city (sodium orange and neon magenta).
	var smog_top := Color(0.015, 0.016, 0.03)
	var smog_horizon := Color(0.3, 0.14, 0.17)
	sky_mat.sky_top_color = smog_top.lerp(Color(0.35, 0.45, 0.6), dayness)
	sky_mat.sky_horizon_color = smog_horizon.lerp(Color(0.75, 0.72, 0.7), dayness).lerp(Color(0.9, 0.45, 0.3), dusk * 0.6)
	sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
	sky_mat.ground_bottom_color = Color(0.03, 0.03, 0.035)
	sky_mat.sun_angle_max = 20.0
	sky_mat.sky_energy_multiplier = lerpf(1.0, 1.0, dayness)
	env.ambient_light_energy = lerpf(0.32, 1.7, dayness)
	if quality == "low":
		# The browser renderer has no bounce light or volumetric fog, so lift the ambient and exposure.
		env.ambient_light_energy *= 1.8
		env.tonemap_exposure = 1.35
	env.ambient_light_sky_contribution = 1.0

	env.fog_light_color = sky_mat.sky_horizon_color
	env.fog_density = lerpf(0.0009, 0.0004, dayness) + rain * 0.0009
	env.fog_sky_affect = 0.35
	env.volumetric_fog_density = 0.004 + rain * 0.007
	env.volumetric_fog_albedo = Color(0.75, 0.75, 0.82)
	env.volumetric_fog_emission = Color(0.012, 0.005, 0.009) * (1.0 - dayness)
	env.volumetric_fog_emission_energy = 1.0
	env.adjustment_saturation = lerpf(1.12, 1.0, dayness)
	env.adjustment_contrast = 1.06

	if rain_fx:
		rain_fx.emitting = rain > 0.02
		rain_fx.amount_ratio = rain
	Events.rain_changed.emit(rain)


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


func _process(_dt: float) -> void:
	if follow and rain_fx:
		rain_fx.global_position = follow.global_position + Vector3(0, 18, 0)
