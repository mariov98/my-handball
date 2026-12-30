extends RefCounted
class_name ArenaLook

## Indoor stadium lighting + HDR / grading for the match WorldEnvironment.
## Forward+ gets SSAO and SSR. Compatibility (smoke / OpenGL3) keeps ACES,
## glow, adjustments and the indoor LUT so readability stays intact.

const FLOOD_HEIGHT := 13.2


static func rendering_method() -> String:
	# Godot 4.3 has no RenderingServer.get_current_rendering_method().
	# Compatibility has no RenderingDevice; Forward+ / Mobile do.
	if RenderingServer.get_rendering_device() == null:
		return "gl_compatibility"
	var method := str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus"))
	return method


static func is_compatibility() -> bool:
	return RenderingServer.get_rendering_device() == null


static func apply_environment(environment: Environment) -> void:
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.035, 0.04, 0.055)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.56, 0.59, 0.64)
	environment.ambient_light_energy = 0.52
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 0.96
	environment.tonemap_white = 1.35
	# Conservative glow: flood lenses and the scoreboard bloom, court stays readable.
	environment.glow_enabled = true
	environment.glow_hdr_threshold = 1.15
	environment.glow_hdr_scale = 1.2
	environment.glow_intensity = 0.16
	environment.glow_bloom = 0.0
	environment.glow_strength = 0.55
	environment.adjustment_enabled = true
	environment.adjustment_brightness = 1.0
	environment.adjustment_contrast = 1.04
	environment.adjustment_saturation = 0.94
	environment.adjustment_color_correction = PbrLibrary.indoor_lut()
	if is_compatibility():
		environment.ssao_enabled = false
		environment.ssr_enabled = false
		return
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	environment.ssao_enabled = true
	environment.ssao_radius = 0.7
	environment.ssao_intensity = 1.15
	environment.ssao_power = 1.15
	environment.ssao_detail = 0.4
	environment.ssr_enabled = true
	environment.ssr_max_steps = 24
	environment.ssr_fade_in = 0.18
	environment.ssr_fade_out = 1.6
	environment.ssr_depth_tolerance = 0.25


static func configure_key(sun: DirectionalLight3D) -> void:
	# Weak indoor key so player contact shadows stay, without an outdoor wash.
	sun.rotation_degrees = Vector3(-78, 22, 0)
	sun.light_energy = 0.50
	sun.light_color = Color(1.0, 0.97, 0.92)
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.38
	sun.light_specular = 0.35


static func configure_fill(fill: DirectionalLight3D) -> void:
	fill.rotation_degrees = Vector3(-38, -160, 0)
	fill.light_energy = 0.34
	fill.light_color = Color(0.74, 0.82, 0.95)
	fill.shadow_enabled = false
	fill.light_specular = 0.12


static func configure_flood(spot: SpotLight3D, x: float, z: float) -> void:
	spot.position = Vector3(x, FLOOD_HEIGHT, z)
	spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	spot.light_color = Color(1.0, 0.96, 0.90)
	spot.light_energy = 4.0 if is_zero_approx(x) else 2.8
	spot.spot_range = 22.0
	spot.spot_angle = 48.0 if is_zero_approx(x) else 42.0
	spot.spot_attenuation = 0.7
	spot.light_specular = 0.55
	# Shadow a few mid-court floods; 12 shadowed spots would swamp Compatibility.
	spot.shadow_enabled = is_zero_approx(x) and absf(z) <= 6.0
	if spot.shadow_enabled:
		spot.shadow_opacity = 0.42
		spot.spot_angle_attenuation = 0.85


static func add_flood_fixture(parent: Node3D, x: float, z: float, index: int = 0) -> void:
	var fixture := Node3D.new()
	fixture.name = "FloodFixture" if index == 0 else "FloodFixture_%d" % index
	fixture.position = Vector3(x, FLOOD_HEIGHT + 0.55, z)
	parent.add_child(fixture)
	var housing := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.55, 0.18, 0.55)
	housing.mesh = box
	housing.material_override = PbrLibrary.metal(Color(0.18, 0.19, 0.21))
	housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fixture.add_child(housing)
	var lens := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.2
	disc.bottom_radius = 0.2
	disc.height = 0.04
	lens.mesh = disc
	lens.position = Vector3(0.0, -0.1, 0.0)
	var lens_mat := StandardMaterial3D.new()
	lens_mat.albedo_color = Color(1.0, 0.96, 0.86)
	lens_mat.emission_enabled = true
	lens_mat.emission = Color(1.0, 0.95, 0.82)
	lens_mat.emission_energy_multiplier = 1.6
	lens_mat.roughness = 0.25
	lens.material_override = lens_mat
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fixture.add_child(lens)


static func add_court_probe(parent: Node3D) -> void:
	if is_compatibility():
		return
	if parent.get_node_or_null("CourtProbe") != null:
		return
	var probe := ReflectionProbe.new()
	probe.name = "CourtProbe"
	probe.size = Vector3(44.0, 10.0, 24.0)
	probe.origin_offset = Vector3(0.0, 3.2, 0.0)
	probe.max_distance = 48.0
	probe.intensity = 0.45
	probe.box_projection = true
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	parent.add_child(probe)
