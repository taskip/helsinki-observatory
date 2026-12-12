extends Node3D

# 1:800 table scale. Geographic extent, centre and terrain grid come from assets/source.json.
const SCALE := 0.00125
# Relief is exaggerated so 0–45 m of central Helsinki terrain reads on the table.
# Buildings stay at true scale on top of it.
const TERRAIN_EXAGGERATION := 2.0
const TERRAIN_STEP := 2 # Sample every second 10 m cell for the table mesh.
# The floor-mode collider uses every third mesh sample (60 m, about 20 cm on the floor).
# Finer cells multiply the triangles each player-body query touches.
const COLLIDER_STEP := 3
const FLOOR_HEIGHT := 3.3
const ROOF_ALLOWANCE := 1.5
const UNKNOWN_FLOORS := 2
const MARKER_LIFT := 0.05
const ROUTE_LIFT := 0.02
# Infrastructure from OpenStreetMap (assets/infrastructure.json). Heights in metres.
# Kinds: 1 road bridge, 2 foot or cycle bridge, 3 rail or tram bridge, 4 rail at grade, 5 tram at grade.
const LINE_SAMPLE := 10.0 # Lines are resampled every 10 m so they follow the terrain.
const GROUND_LIFT := 0.4
const DECK_THICKNESS := 1.5
const LAND_CLEARANCE := 1.0
const WATER_CLEARANCE := 4.0
const CLEARANCE_RAMP := 20.0 # Bridges reach full clearance this far from their ends.
# Parallel ways (a footway beside a cycleway, tracks side by side) overlap at the same height.
# Each line gets a small extra lift so overlapping ribbons do not flicker.
const OVERLAP_STEP := 0.05
const INFRA_COLORS := {1: Color("#5f6266"), 2: Color("#c9b99a"), 3: Color("#5a4a40"), 4: Color("#4a3e36"),
	5: Color("#6d5f80")}
const DECK_SIDE := Color("#b9b6ae")

static var footprint_mesh: ArrayMesh
static var terrain_mesh: ArrayMesh
static var terrain_shape: HeightMapShape3D
static var infrastructure_mesh: ArrayMesh
static var terrain_vertices := PackedVector3Array()
static var source: Dictionary
static var heights := PackedByteArray()
@onready var data_dir: String = get_script().resource_path.get_base_dir().path_join("assets")
var size := Vector2.ZERO
var center := Vector2.ZERO
var buildings: MeshInstance3D
var terrain: MeshInstance3D
# Bridges and rail lines; walk-through like the buildings.
var infrastructure: MeshInstance3D
# Terrain collider for floor mode. It stays off (layer 0) while the map is on the table.
var walkable := StaticBody3D.new()
var overlays := Node3D.new()
var tram: MeshInstance3D
var route: MeshInstance3D
var fixture := Node3D.new()

func _ready() -> void:
	if source.is_empty():
		source = JSON.parse_string(FileAccess.get_file_as_string(data_dir.path_join("source.json")))
		heights = FileAccess.get_file_as_bytes(data_dir.path_join(source.terrain.file))
	var bounds: Array = source.bounds
	size = Vector2(bounds[2] - bounds[0], bounds[3] - bounds[1]) * SCALE
	center = Vector2(source.center[0], source.center[1])
	if terrain_mesh == null:
		terrain_mesh = build_terrain()
	terrain = mesh_instance(terrain_mesh, self)
	if terrain_shape == null:
		terrain_shape = build_terrain_shape()
	var collision := CollisionShape3D.new()
	collision.shape = terrain_shape
	# HeightMapShape3D samples are one unit apart; a uniform scale sets the real spacing.
	collision.scale = Vector3.ONE * terrain_spacing()
	walkable.collision_layer = 0
	walkable.collision_mask = 0
	walkable.add_child(collision)
	add_child(walkable)
	if footprint_mesh == null:
		footprint_mesh = build_footprints()
	buildings = mesh_instance(footprint_mesh, self)
	if infrastructure_mesh == null:
		infrastructure_mesh = build_infrastructure()
	infrastructure = mesh_instance(infrastructure_mesh, self)
	add_child(overlays)
	overlays.add_child(fixture)
	for location in [Vector2(24.938, 60.169), Vector2(24.942, 60.171), Vector2(24.952, 60.169)]:
		var marker := make_marker(fixture)
		marker.position = map_position(location.x, location.y)
	tram = make_marker(overlays)
	tram.hide()
	route = mesh_instance(null, overlays)

func mesh_instance(mesh: Mesh, parent: Node3D) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = mesh
	parent.add_child(item)
	return item

func make_marker(parent: Node3D) -> MeshInstance3D:
	var body := SphereMesh.new()
	body.radius = 0.027
	body.height = 0.054
	body.radial_segments = 12
	body.rings = 6
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color("#ff9d30")
	body.material = material
	return mesh_instance(body, parent)

# Ground elevation in metres (N2000) at a table-local point, bilinear between 10 m cell centres.
# Sea and no-data cells read as sea level.
func elevation(local_x: float, local_z: float) -> float:
	var grid: Dictionary = source.terrain
	var columns: int = grid.columns
	var rows: int = grid.rows
	var cell: float = grid.cell
	var bounds: Array = source.bounds
	var column: float = (local_x / SCALE + center.x - bounds[0]) / cell - 0.5
	var row: float = (bounds[3] - (center.y - local_z / SCALE)) / cell - 0.5
	column = clampf(column, 0.0, columns - 1.001)
	row = clampf(row, 0.0, rows - 1.001)
	var c0 := int(column)
	var r0 := int(row)
	var fx: float = column - c0
	var fy: float = row - r0
	var total := 0.0
	for corner in [[c0, r0, (1 - fx) * (1 - fy)], [c0 + 1, r0, fx * (1 - fy)],
			[c0, r0 + 1, (1 - fx) * fy], [c0 + 1, r0 + 1, fx * fy]]:
		var value := heights.decode_s16((corner[1] * columns + corner[0]) * 2)
		total += (maxf(value / 10.0, 0.0) if value != -32768 else 0.0) * corner[2]
	return total

func surface_y(local_x: float, local_z: float) -> float:
	return elevation(local_x, local_z) * SCALE * TERRAIN_EXAGGERATION

func street_texture() -> Texture2D:
	# street-map.png.import uses the "keep" importer, so the PNG ships as-is and is read
	# directly here. That gives mipmaps and works the same in any host project.
	var image := Image.new()
	if image.load_png_from_buffer(FileAccess.get_file_as_bytes(data_dir.path_join("street-map.png"))) != OK:
		push_error("The Helsinki street map could not be read")
		return null
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

func build_terrain() -> ArrayMesh:
	var grid: Dictionary = source.terrain
	var columns := int(grid.columns) / TERRAIN_STEP + 1
	var rows := int(grid.rows) / TERRAIN_STEP + 1
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for row in rows:
		for column in columns:
			var uv := Vector2(column / float(columns - 1), row / float(rows - 1))
			var x := (uv.x - 0.5) * size.x
			var z := (uv.y - 0.5) * size.y
			vertices.append(Vector3(x, surface_y(x, z), z))
			uvs.append(uv)
	var dx := size.x / (columns - 1)
	var dz := size.y / (rows - 1)
	for row in rows:
		for column in columns:
			var left := vertices[row * columns + maxi(column - 1, 0)].y
			var right := vertices[row * columns + mini(column + 1, columns - 1)].y
			var up := vertices[maxi(row - 1, 0) * columns + column].y
			var down := vertices[mini(row + 1, rows - 1) * columns + column].y
			normals.append(Vector3((left - right) / (2.0 * dx), 1.0, (up - down) / (2.0 * dz)).normalized())
			if row < rows - 1 and column < columns - 1:
				var a := row * columns + column
				indices.append_array([a, a + 1, a + columns, a + 1, a + columns + 1, a + columns])
	# Dark skirt from the relief down to the table top along all four edges.
	var edges := [range(columns), range(columns).map(func(c): return (rows - 1) * columns + c),
		range(rows).map(func(r): return r * columns), range(rows).map(func(r): return r * columns + columns - 1)]
	for edge: Array in edges:
		for i in edge.size() - 1:
			var a := vertices[edge[i]]
			var b := vertices[edge[i + 1]]
			var base := vertices.size()
			var outward := Vector3(signf(a.x) if is_equal_approx(a.x, b.x) else 0.0, 0,
				signf(a.z) if is_equal_approx(a.z, b.z) else 0.0)
			for point in [a, b, Vector3(b.x, 0, b.z), Vector3(a.x, 0, a.z)]:
				vertices.append(point)
				normals.append(outward)
				uvs.append(Vector2(-1, -1))
			indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := StandardMaterial3D.new()
	material.albedo_texture = street_texture()
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	material.texture_repeat = false
	material.roughness = 0.95
	# Keep the paper map from saturating under room and host lights.
	material.albedo_color = Color(0.8, 0.8, 0.8)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, material)
	return mesh

func terrain_spacing() -> float:
	return size.x / (int(source.terrain.columns) / TERRAIN_STEP / COLLIDER_STEP)

# The terrain mesh starts with its height grid, row by row from the north edge, which is the
# HeightMapShape3D layout. The collider takes every COLLIDER_STEP-th sample, and heights are
# divided by the spacing that the collider's scale restores.
func build_terrain_shape() -> HeightMapShape3D:
	var mesh_columns := int(source.terrain.columns) / TERRAIN_STEP + 1
	var mesh_rows := int(source.terrain.rows) / TERRAIN_STEP + 1
	assert((mesh_columns - 1) % COLLIDER_STEP == 0 and (mesh_rows - 1) % COLLIDER_STEP == 0,
		"The collider step must divide the terrain grid")
	var columns := (mesh_columns - 1) / COLLIDER_STEP + 1
	var rows := (mesh_rows - 1) / COLLIDER_STEP + 1
	var spacing := terrain_spacing()
	assert(is_equal_approx(spacing, size.y / (rows - 1)), "Terrain grid spacing must be square")
	var vertices: PackedVector3Array = terrain_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var data := PackedFloat32Array()
	data.resize(columns * rows)
	for row in rows:
		for column in columns:
			var vertex := vertices[row * COLLIDER_STEP * mesh_columns + column * COLLIDER_STEP]
			data[row * columns + column] = vertex.y / spacing
	var shape := HeightMapShape3D.new()
	shape.map_width = columns
	shape.map_depth = rows
	shape.map_data = data
	return shape

# Floor mode: the player walks on the relief (buildings stay walk-through).
func set_walkable(enabled: bool) -> void:
	walkable.collision_layer = 1 if enabled else 0

func build_footprints() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.9
	surface.set_material(material)
	var rings: Array = JSON.parse_string(FileAccess.get_file_as_string(data_dir.path_join("footprints.json")))
	for ring: Array in rings:
		var floors: int = ring[0] if ring[0] > 0 else UNKNOWN_FLOORS
		var outline := PackedVector2Array()
		for i in range(1, ring.size(), 2):
			outline.append(Vector2(ring[i], -ring[i + 1]) * SCALE / 10.0)
		var roof := Geometry2D.triangulate_polygon(outline)
		if roof.is_empty():
			continue
		var low := INF
		var mean := 0.0
		for point in outline:
			var ground := surface_y(point.x, point.y)
			low = minf(low, ground)
			mean += ground / outline.size()
		var bottom := low - 0.002
		var top := mean + (floors * FLOOR_HEIGHT + ROOF_ALLOWANCE) * SCALE
		# Lighter roofs for taller blocks keep adjacent buildings distinct.
		surface.set_color(Color("#b4bac2").lerp(Color("#d3cbbb"), clampf(floors / 10.0, 0.0, 1.0)))
		surface.set_normal(Vector3.UP)
		for index in roof:
			var point := outline[index]
			surface.add_vertex(Vector3(point.x, top, point.y))
		# Outward wall normals from the ring's winding, so walls shade like real facades.
		var winding := 1.0 if Geometry2D.is_polygon_clockwise(outline) else -1.0
		surface.set_color(Color("#7d8894") if ring[0] > 0 else Color("#8f8a80"))
		for i in outline.size():
			var a := outline[i]
			var b := outline[(i + 1) % outline.size()]
			var edge := (b - a).normalized()
			surface.set_normal(Vector3(-edge.y, 0, edge.x) * winding)
			for point in [Vector3(a.x, bottom, a.y), Vector3(b.x, bottom, b.y), Vector3(b.x, top, b.y),
					Vector3(a.x, bottom, a.y), Vector3(b.x, top, b.y), Vector3(a.x, top, a.y)]:
				surface.add_vertex(point)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return surface.commit()

# Height of the drawn terrain mesh (not the 10 m bilinear model) at a table-local point,
# following its triangle split, so lines laid on the map stay just above its surface.
func mesh_y(local_x: float, local_z: float) -> float:
	if terrain_vertices.is_empty():
		terrain_vertices = terrain_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var vertices := terrain_vertices
	var columns := int(source.terrain.columns) / TERRAIN_STEP + 1
	var rows := int(source.terrain.rows) / TERRAIN_STEP + 1
	var u := clampf((local_x / size.x + 0.5) * (columns - 1), 0.0, columns - 1.001)
	var v := clampf((local_z / size.y + 0.5) * (rows - 1), 0.0, rows - 1.001)
	var c := int(u)
	var r := int(v)
	var fx := u - c
	var fy := v - r
	var a := r * columns + c
	var h00 := vertices[a].y
	var h10 := vertices[a + 1].y
	var h01 := vertices[a + columns].y
	var h11 := vertices[a + columns + 1].y
	if fx + fy <= 1.0:
		return h00 + fx * (h10 - h00) + fy * (h01 - h00)
	return h11 + (1.0 - fx) * (h01 - h11) + (1.0 - fy) * (h10 - h11)

# Builds ribbons for bridges and rail lines, and slabs for bridge outlines. OpenStreetMap has no
# deck heights and the elevation model is bare ground, so a deck runs straight between the
# terrain at its two ends and is raised to clear the ground or water beneath it.
func build_infrastructure() -> ArrayMesh:
	var path := data_dir.path_join("infrastructure.json")
	if not source.has("infrastructure") or not FileAccess.file_exists(path):
		return null
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var unit := SCALE * TERRAIN_EXAGGERATION
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.85
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface.set_material(material)
	var bridge_samples: Array[Vector3] = [] # Table-local x, deck height in metres, z.
	var index := 0
	for line: Array in data.lines:
		index += 1
		var overlap := (kind_order(line[0]) * 4 + index % 4) * OVERLAP_STEP
		var kind: int = line[0]
		var layer: int = line[1]
		var width: float = line[2] / 10.0
		var points := PackedVector2Array()
		for i in range(3, line.size(), 2):
			points.append(Vector2(line[i], -line[i + 1]) * SCALE / 10.0)
		points = resample_line(points, LINE_SAMPLE * SCALE)
		if points.size() < 2:
			continue
		var heights := PackedFloat32Array()
		heights.resize(points.size())
		for i in points.size():
			heights[i] = mesh_y(points[i].x, points[i].y) / unit
		if layer > 0:
			heights = deck_profile(points, heights)
			for i in points.size():
				heights[i] += overlap
			for i in points.size():
				bridge_samples.append(Vector3(points[i].x, heights[i], points[i].y))
			ribbon(surface, points, heights, width * SCALE, unit, INFRA_COLORS[kind], DECK_THICKNESS * SCALE)
		else:
			for i in points.size():
				heights[i] += GROUND_LIFT + overlap
			ribbon(surface, points, heights, width * SCALE, unit, INFRA_COLORS[kind], 0.0)
	for deck: Array in data.decks:
		var outline := PackedVector2Array()
		for i in range(1, deck.size(), 2):
			outline.append(Vector2(deck[i], -deck[i + 1]) * SCALE / 10.0)
		deck_slab(surface, outline, bridge_samples, unit)
	return surface.commit()

# Rail draws over roads, roads over footways where they overlap.
func kind_order(kind: int) -> int:
	return {2: 0, 1: 1, 5: 2, 4: 3, 3: 3}.get(kind, 0)

# Splits each segment so no piece is longer than `step` (table units).
func resample_line(points: PackedVector2Array, step: float) -> PackedVector2Array:
	var result := PackedVector2Array([points[0]])
	for i in range(1, points.size()):
		var a := points[i - 1]
		var b := points[i]
		var pieces := maxi(1, ceili(a.distance_to(b) / step))
		for piece in range(1, pieces + 1):
			result.append(a.lerp(b, piece / float(pieces)))
	var unique := PackedVector2Array()
	for point in result:
		if unique.is_empty() or not point.is_equal_approx(unique[-1]):
			unique.append(point)
	return unique

# Deck heights in metres: a straight line between the ground at both ends, raised where needed to
# clear the ground or water beneath. The clearance ramps in from the ends so decks meet the banks.
# OSM layers only order crossings, so they do not set heights; parallel ways on one bridge agree.
func deck_profile(points: PackedVector2Array, ground: PackedFloat32Array) -> PackedFloat32Array:
	var distance := PackedFloat32Array([0.0])
	for i in range(1, points.size()):
		distance.append(distance[-1] + points[i].distance_to(points[i - 1]) / SCALE)
	var total := maxf(distance[-1], 0.001)
	var deck := PackedFloat32Array()
	for i in points.size():
		var straight := lerpf(ground[0], ground[-1], distance[i] / total)
		var clearance := WATER_CLEARANCE if ground[i] <= 0.3 else LAND_CLEARANCE
		var ramp := clampf(minf(distance[i], total - distance[i]) / CLEARANCE_RAMP, 0.0, 1.0)
		deck.append(maxf(straight, ground[i] + clearance * ramp))
	return deck

# A flat strip along the points with mitred joints. With a thickness it also gets side faces,
# so a bridge deck reads as a slab from below and the side.
func ribbon(surface: SurfaceTool, points: PackedVector2Array, heights: PackedFloat32Array, width: float,
		unit: float, color: Color, thickness: float) -> void:
	var half := width / 2.0
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	for i in points.size():
		var before := (points[i] - points[maxi(i - 1, 0)]).normalized()
		var after := (points[mini(i + 1, points.size() - 1)] - points[i]).normalized()
		var direction := (before + after).normalized()
		if direction == Vector2.ZERO:
			direction = after if after != Vector2.ZERO else before
		var normal := Vector2(-direction.y, direction.x)
		var reference := Vector2(-after.y, after.x) if i == 0 else Vector2(-before.y, before.x)
		var miter := half / clampf(normal.dot(reference), 0.5, 1.0)
		var y := heights[i] * unit
		left.append(Vector3(points[i].x + normal.x * miter, y, points[i].y + normal.y * miter))
		right.append(Vector3(points[i].x - normal.x * miter, y, points[i].y - normal.y * miter))
	for i in range(1, points.size()):
		surface.set_color(color)
		surface.set_normal(Vector3.UP)
		for point in [left[i - 1], right[i - 1], right[i], left[i - 1], right[i], left[i]]:
			surface.add_vertex(point)
		if thickness > 0.0:
			surface.set_color(DECK_SIDE)
			for side in [[left[i - 1], left[i]], [right[i], right[i - 1]]]:
				var a: Vector3 = side[0]
				var b: Vector3 = side[1]
				var edge := Vector2(b.x - a.x, b.z - a.z).normalized()
				surface.set_normal(Vector3(edge.y, 0, -edge.x))
				var down := Vector3(0, thickness, 0)
				for point in [a, b, b - down, a, b - down, a - down]:
					surface.add_vertex(point)

# A bridge outline from OpenStreetMap, drawn as a slab whose top follows the nearest deck samples
# of the bridge ways it carries. Outlines with no bridge way inside are skipped.
func deck_slab(surface: SurfaceTool, outline: PackedVector2Array, samples: Array[Vector3], unit: float) -> void:
	var carried: Array[Vector3] = []
	var box := Rect2(outline[0], Vector2.ZERO)
	for point in outline:
		box = box.expand(point)
	for sample in samples:
		if box.has_point(Vector2(sample.x, sample.z)) and Geometry2D.is_point_in_polygon(Vector2(sample.x, sample.z), outline):
			carried.append(sample)
	var triangles := Geometry2D.triangulate_polygon(outline)
	if carried.is_empty() or triangles.is_empty():
		return
	var top := PackedVector3Array()
	for point in outline:
		var nearest := carried[0]
		for sample in carried:
			if Vector2(sample.x, sample.z).distance_squared_to(point) < Vector2(nearest.x, nearest.z).distance_squared_to(point):
				nearest = sample
		# Slightly below the carried ribbons so they draw on top.
		top.append(Vector3(point.x, (nearest.y - 0.3) * unit, point.y))
	surface.set_color(DECK_SIDE)
	surface.set_normal(Vector3.UP)
	for index in triangles:
		surface.add_vertex(top[index])
	var winding := 1.0 if Geometry2D.is_polygon_clockwise(outline) else -1.0
	var down := Vector3(0, DECK_THICKNESS * SCALE, 0)
	for i in top.size():
		var a := top[i]
		var b := top[(i + 1) % top.size()]
		var edge := Vector2(b.x - a.x, b.z - a.z).normalized()
		surface.set_normal(Vector3(-edge.y, 0, edge.x) * winding)
		for point in [a, b, b - down, a, b - down, a - down]:
			surface.add_vertex(point)

# ETRS89 / TM35FIN (EPSG:3067), Transverse Mercator forward series on GRS80.
# The viewport is in central Helsinki, within the projection's central zone.
func map_position(lon: float, lat: float) -> Vector3:
	const A0 := 6378137.0
	const F := 1.0 / 298.257222101
	const E2 := F * (2.0 - F)
	const EP2 := E2 / (1.0 - E2)
	const K := 0.9996
	var phi := deg_to_rad(lat)
	var c := EP2 * cos(phi) ** 2
	var t := tan(phi) ** 2
	var a := deg_to_rad(lon - 27.0) * cos(phi)
	var n := A0 / sqrt(1.0 - E2 * sin(phi) ** 2)
	var m := A0 * ((1.0 - E2 / 4.0 - 3.0 * E2 ** 2 / 64.0 - 5.0 * E2 ** 3 / 256.0) * phi
		- (3.0 * E2 / 8.0 + 3.0 * E2 ** 2 / 32.0 + 45.0 * E2 ** 3 / 1024.0) * sin(2.0 * phi)
		+ (15.0 * E2 ** 2 / 256.0 + 45.0 * E2 ** 3 / 1024.0) * sin(4.0 * phi)
		- 35.0 * E2 ** 3 / 3072.0 * sin(6.0 * phi))
	var east := 500000.0 + K * n * (a + (1.0 - t + c) * a ** 3 / 6.0
		+ (5.0 - 18.0 * t + t ** 2 + 72.0 * c - 58.0 * EP2) * a ** 5 / 120.0)
	var north := K * (m + n * tan(phi) * (a ** 2 / 2.0 + (5.0 - t + 9.0 * c + 4.0 * c ** 2) * a ** 4 / 24.0
		+ (61.0 - 58.0 * t + t ** 2 + 600.0 * c - 330.0 * EP2) * a ** 6 / 720.0))
	var x := (east - center.x) * SCALE
	var z := -(north - center.y) * SCALE
	return Vector3(x, surface_y(x, z) + MARKER_LIFT, z)

func projected(coordinates: Variant) -> Variant:
	if not coordinates is Array or coordinates.size() != 2:
		return null
	var lon: Variant = coordinates[0]
	var lat: Variant = coordinates[1]
	if not (lon is float or lon is int) or not (lat is float or lat is int):
		return null
	if not (lon >= 24.8 and lon <= 25.1 and lat >= 60.0 and lat <= 60.3):
		return null
	var point := map_position(lon, lat)
	return point if absf(point.x) <= size.x / 2.0 and absf(point.z) <= size.y / 2.0 else null

func set_tram(vehicle: Dictionary) -> void:
	var point: Variant = projected([vehicle.get("lon"), vehicle.get("lat")])
	tram.visible = point != null
	if point != null:
		tram.position = point

func set_route(coordinates: Variant) -> void:
	if not coordinates is Array or coordinates.size() < 2 or coordinates.size() > 2000:
		return
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = Color("#c45817")
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material)
	var drew := false
	for index in range(1, coordinates.size()):
		var a: Variant = projected(coordinates[index - 1])
		var b: Variant = projected(coordinates[index])
		if a == null or b == null or a.is_equal_approx(b):
			continue
		a.y += ROUTE_LIFT - MARKER_LIFT
		b.y += ROUTE_LIFT - MARKER_LIFT
		var across: Vector3 = (b - a).normalized().cross(Vector3.UP) * 0.009
		for point in [a - across, a + across, b + across, a - across, b + across, b - across]:
			surface.add_vertex(point)
		drew = true
	route.mesh = surface.commit() if drew else null
