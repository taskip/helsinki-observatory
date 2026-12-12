extends "room.gd"

const MapView = preload("helsinki_map.gd")
const WIDTH := 20.0 # X
const DEPTH := 24.0 # Z
const HEIGHT := 7.0
const WALL := 0.2
const SILL := 1.0
const LINTEL := 5.2
const BAY := 4.0
const TABLE_CENTER := Vector3(0, 0, -1.0)
const TABLE_TOP := 0.96
# The observatory sits on an upper floor; the generic city's streets are this far below.
const STREET_LEVEL := -30.0
const CITY_RADIUS := 170.0
const SKY_RADIUS := 260.0
const GLASS := Color(0.62, 0.78, 0.9, 0.14)
# Map control panel on the back wall, right of the return portal.
const PANEL_X := 5.0
const PANEL_HEIGHT := 1.4
const PANEL_SPACING := 0.8
# Floor mode: the map spans the room's inner width (side wall to side wall), north to the back wall.
const FLOOR_LIFT := 0.005
const DIMMED := Color(0.15, 0.2, 0.25, 0.45)
var map_view = MapView.new()
var table := Node3D.new()
var floor_mode := false
var floor_label: Label3D
var buildings_label: Label3D
var markers_label: Label3D
var infrastructure_label: Label3D

func _ready() -> void:
	box(Vector3(0, -0.12, 0), Vector3(WIDTH, 0.24, DEPTH), FLOOR, true)
	box(Vector3(0, HEIGHT + 0.1, 0), Vector3(WIDTH, 0.2, DEPTH), STEEL)
	# Solid back wall carries the return portal and the title.
	box(Vector3(0, HEIGHT / 2.0, -DEPTH / 2.0 + WALL / 2.0), Vector3(WIDTH, HEIGHT, WALL), STEEL, true)
	window_wall(Vector3(0, 0, DEPTH / 2.0 - WALL / 2.0), WIDTH, Vector3.RIGHT)
	for direction in [-1, 1]:
		window_wall(Vector3(direction * (WIDTH / 2.0 - WALL / 2.0), 0, 0), DEPTH, Vector3.BACK)
	portal(Vector3(-6.2, 0, -DEPTH / 2.0 + 1.05), AQUA, "RETURN PORTAL")
	sign_at(Vector3(2.6, 4.6, -DEPTH / 2.0 + 0.25), "HELSINKI\nTRANSPORTATION OBSERVATORY", AQUA, 120)
	build_table()
	map_panel()
	add_child(map_view)
	set_floor_mode(false)
	ceiling_lights()
	cityscape()

# The table is visual only, so a player can walk into the map. Floor mode hides it.
func build_table() -> void:
	add_child(table)
	var parts: Array[Node3D] = []
	for direction in [-1, 1]:
		parts.append(box(Vector3(direction * 5.6, 0.012, TABLE_CENTER.z), Vector3(0.07, 0.025, 9.0), AMBER))
		parts.append(box(Vector3(direction * 3.0, 0.42, TABLE_CENTER.z), Vector3(0.3, 0.84, 4.6), STEEL))
	parts.append(box(Vector3(0, 0.012, TABLE_CENTER.z + 4.5), Vector3(11.2, 0.025, 0.07), AMBER))
	parts.append(box(Vector3(0, 0.012, TABLE_CENTER.z - 4.5), Vector3(11.2, 0.025, 0.07), AMBER))
	parts.append(box(TABLE_CENTER + Vector3(0, 0.87, 0), Vector3(7.85, 0.18, 5.95), STEEL))
	var front := TABLE_CENTER.z + 2.975
	parts.append(sign_at(Vector3(0, 1.032, front + 0.035), "CENTRAL HELSINKI · CITY SURVEY SERVICES · CC BY 4.0 · BRIDGES AND RAIL © OPENSTREETMAP CONTRIBUTORS", AQUA, 22))
	for part in parts:
		part.reparent(table, false)

# Wall-mounted map switches: bridges and rail, buildings, transit markers and table/floor mode.
func map_panel() -> void:
	var face := -DEPTH / 2.0 + WALL + 0.07
	var middle := PANEL_X - PANEL_SPACING / 2.0
	sign_at(Vector3(middle, PANEL_HEIGHT + 0.45, face), "MAP", AQUA, 40)
	sign_at(Vector3(middle, PANEL_HEIGHT - 0.4, face),
		"City Survey Services · CC BY 4.0
Bridges and rail © OpenStreetMap contributors · ODbL", AQUA, 18)
	infrastructure_label = switch_at(Vector3(PANEL_X - 2.0 * PANEL_SPACING, PANEL_HEIGHT, face), AQUA, "infrastructure", "INFRA", toggle_infrastructure)
	buildings_label = switch_at(Vector3(PANEL_X - PANEL_SPACING, PANEL_HEIGHT, face), AQUA, "buildings", "BUILDINGS", toggle_buildings)
	markers_label = switch_at(Vector3(PANEL_X, PANEL_HEIGHT, face), AQUA, "markers", "MARKERS", toggle_markers)
	floor_label = switch_at(Vector3(PANEL_X + PANEL_SPACING, PANEL_HEIGHT, face), AQUA, "floor", "FLOOR MAP", toggle_floor)

# A wall of glass bays between a solid sill band and lintel band, with one collider for the full wall.
func window_wall(at: Vector3, length: float, along: Vector3) -> void:
	var across := Vector3(along.z, 0, along.x).abs()
	var extent := along.abs() * length + across * WALL
	var flat := Vector3(1, 0, 1)
	box(at + Vector3(0, SILL / 2.0, 0), extent * flat + Vector3(0, SILL, 0), STEEL)
	box(at + Vector3(0, (LINTEL + HEIGHT) / 2.0, 0), extent * flat + Vector3(0, HEIGHT - LINTEL, 0), STEEL)
	var bays := roundi(length / BAY)
	for index in bays + 1:
		var offset := along * (-length / 2.0 + index * length / bays)
		box(at + offset + Vector3(0, (SILL + LINTEL) / 2.0, 0),
			along.abs() * 0.3 + across * (WALL + 0.06) + Vector3(0, LINTEL - SILL, 0), STEEL)
	var pane := MeshInstance3D.new()
	var glass := BoxMesh.new()
	glass.size = extent * flat + Vector3(0, LINTEL - SILL, 0) - across * (WALL - 0.03)
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = GLASS
	material.roughness = 0.08
	material.metallic_specular = 0.9
	glass.material = material
	pane.mesh = glass
	pane.position = at + Vector3(0, (SILL + LINTEL) / 2.0, 0)
	add_child(pane)
	var holder := Node3D.new()
	holder.position = at + Vector3(0, HEIGHT / 2.0, 0)
	add_child(holder)
	collider(holder, extent + Vector3(0, HEIGHT, 0), STATIC_WORLD)

func ceiling_lights() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#fff3dc")
	material.emission_enabled = true
	material.emission = Color("#ffe8c2")
	material.emission_energy_multiplier = 2.0
	for x in [-5.0, 5.0]:
		for z in [-7.0, 0.0, 7.0]:
			var strip := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			mesh.size = Vector3(0.3, 0.06, 4.0)
			mesh.material = material
			strip.mesh = mesh
			strip.position = Vector3(x, HEIGHT - 0.03, z)
			add_child(strip)
	for x in [-5.0, 5.0]:
		for z in [-6.0, 5.0]:
			var light := OmniLight3D.new()
			light.position = Vector3(x, HEIGHT - 1.0, z)
			light.omni_range = 16.0
			light.light_energy = 0.45
			light.light_color = Color("#ffe9cc")
			add_child(light)

# Generic dusk city: one MultiMesh of lit blocks below the windows, a ground plane and a sky band.
func cityscape() -> void:
	var city := Node3D.new()
	city.name = "Cityscape"
	add_child(city)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var transforms: Array[Transform3D] = []
	var lot := 15.0
	var reach := int(CITY_RADIUS / lot)
	for row in range(-reach, reach + 1):
		for column in range(-reach, reach + 1):
			var spot := Vector3(column * lot, 0, row * lot)
			var distance := Vector2(spot.x, spot.z).length()
			if (absf(spot.x) < WIDTH / 2.0 + 30.0 and absf(spot.z) < DEPTH / 2.0 + 30.0) or distance > CITY_RADIUS:
				continue
			if rng.randf() < 0.15:
				continue # Streets and squares.
			var tall := rng.randf() < 0.08
			var height := rng.randf_range(45.0, 85.0) if tall else rng.randf_range(10.0, 30.0)
			var footprint := Vector3(rng.randf_range(9.0, 14.0), height, rng.randf_range(9.0, 14.0))
			var jitter := Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
			var basis := Basis.from_euler(Vector3(0, rng.randf_range(-0.08, 0.08), 0)).scaled(footprint)
			transforms.append(Transform3D(basis, spot + jitter + Vector3(0, STREET_LEVEL + height / 2.0, 0)))
	var blocks := MultiMesh.new()
	blocks.transform_format = MultiMesh.TRANSFORM_3D
	blocks.mesh = BoxMesh.new()
	blocks.instance_count = transforms.size()
	for index in transforms.size():
		blocks.set_instance_transform(index, transforms[index])
	var facades := MultiMeshInstance3D.new()
	facades.multimesh = blocks
	facades.material_override = facade_material(rng)
	city.add_child(facades)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * SKY_RADIUS * 2.0
	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_color = Color("#1b2026")
	asphalt.roughness = 1.0
	plane.material = asphalt
	ground.mesh = plane
	ground.position.y = STREET_LEVEL
	city.add_child(ground)
	var sky := MeshInstance3D.new()
	var band := CylinderMesh.new()
	band.top_radius = SKY_RADIUS
	band.bottom_radius = SKY_RADIUS
	band.height = 180.0
	band.cap_top = false
	band.cap_bottom = false
	band.radial_segments = 48
	band.flip_faces = true
	var gradient := Gradient.new()
	# Offset 0 is the bottom of the band (street level - 30 m), 1 the top.
	gradient.offsets = PackedFloat32Array([0.0, 0.17, 0.27, 0.4, 0.62, 1.0])
	gradient.colors = PackedColorArray([Color("#1d1820"), Color("#6a4648"), Color("#e7a06a"), Color("#6a6c94"), Color("#28386a"), Color("#0a1328")])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2(0, 0)
	texture.fill_to = Vector2(0, 1)
	texture.width = 4
	texture.height = 128
	var dusk := StandardMaterial3D.new()
	dusk.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dusk.albedo_texture = texture
	band.material = dusk
	sky.mesh = band
	sky.position.y = STREET_LEVEL + 60.0 # Band spans street level - 30 m to + 150 m.
	city.add_child(sky)

# Dark facades with a random pattern of warm lit windows, mapped in world space so every block
# gets the same window size regardless of its scale.
func facade_material(rng: RandomNumberGenerator) -> StandardMaterial3D:
	const CELL := 8
	const COLUMNS := 12
	const FLOORS := 12
	var albedo := Image.create(COLUMNS * CELL, FLOORS * CELL, false, Image.FORMAT_RGB8)
	var glow := Image.create(COLUMNS * CELL, FLOORS * CELL, false, Image.FORMAT_RGB8)
	albedo.fill(Color("#2a3038"))
	glow.fill(Color.BLACK)
	for floor_index in FLOORS:
		for column in COLUMNS:
			var window := Rect2i(column * CELL + 2, floor_index * CELL + 2, CELL - 4, CELL - 3)
			var lit := rng.randf() < 0.38
			var tint := Color("#ffd49a").lerp(Color("#cfe4ff"), rng.randf() * 0.5) * rng.randf_range(0.6, 1.0)
			albedo.fill_rect(window, tint if lit else Color("#161b22"))
			if lit:
				glow.fill_rect(window, tint)
	albedo.generate_mipmaps()
	glow.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(albedo)
	material.emission_enabled = true
	material.emission_texture = ImageTexture.create_from_image(glow)
	material.emission_energy_multiplier = 1.6
	material.roughness = 0.85
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	# One texture repeat spans 12 bays of 2.5 m and 12 floors of 3.5 m.
	material.uv1_scale = Vector3(1.0 / (COLUMNS * 2.5), 1.0 / (FLOORS * 3.5), 1.0 / (COLUMNS * 2.5))
	return material

func show_demo_markers(show_markers: bool) -> void:
	map_view.fixture.visible = show_markers

func set_vehicle(vehicle: Dictionary) -> void:
	map_view.set_tram(vehicle)

func set_journey_shape(coordinates: Variant) -> void:
	map_view.set_route(coordinates)

func toggle_markers() -> void:
	map_view.overlays.visible = not map_view.overlays.visible
	markers_label.modulate = STEEL if map_view.overlays.visible else DIMMED

func toggle_buildings() -> void:
	map_view.buildings.visible = not map_view.buildings.visible
	buildings_label.modulate = STEEL if map_view.buildings.visible else DIMMED

func toggle_infrastructure() -> void:
	map_view.infrastructure.visible = not map_view.infrastructure.visible
	infrastructure_label.modulate = STEEL if map_view.infrastructure.visible else DIMMED

func toggle_floor() -> void:
	set_floor_mode(not floor_mode)

# Table mode: 1:800 on a walk-through table. Floor mode: the same map scaled uniformly to the
# room's inner width (about 1:306), lying on the floor with walkable terrain.
func set_floor_mode(enabled: bool) -> void:
	floor_mode = enabled
	table.visible = not enabled
	if enabled:
		var factor: float = (WIDTH - 2.0 * WALL) / map_view.size.x
		map_view.scale = Vector3.ONE * factor
		map_view.position = Vector3(0, FLOOR_LIFT, 0)
	else:
		map_view.scale = Vector3.ONE
		map_view.position = TABLE_CENTER + Vector3(0, TABLE_TOP + 0.013, 0)
	map_view.set_walkable(enabled)
	floor_label.text = "TABLE MAP" if enabled else "FLOOR MAP"
