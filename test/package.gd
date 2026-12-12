extends SceneTree

class PointerEvent extends RefCounted:
	var event_type: int

	func _init(type: int) -> void:
		event_type = type

var returns := 0

func _initialize() -> void:
	run.call_deferred()

func require(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition

func run() -> void:
	var scene := load("res://relocated/observatory.tscn") as PackedScene
	if not require(scene != null, "The relocated package could not load"):
		return
	var world := scene.instantiate()
	root.add_child(world)
	world.position = Vector3(24, 0, 60)
	world.rotation.y = PI / 2.0
	var entry := world.get_node_or_null("Main") as Marker3D
	if not require(entry != null and entry.global_position.distance_to(world.to_global(Vector3(1.5, 0.05, 6.5))) < 0.001,
			"Arrival marker failed to follow the host mount transform"):
		return
	if not require(root.find_children("*", "Camera3D", true, false).is_empty()
			and root.find_children("*", "XROrigin3D", true, false).is_empty(),
			"The package added its own camera or XR rig"):
		return
	if not require(world.map_view.buildings.mesh.get_faces().size() > 20000, "Relocated building data did not load"):
		return
	var buttons := {}
	for target in get_nodes_in_group("pointer_body3d"):
		if not require(target.collision_layer == 1 << 22, "Control did not use the school's UI layer"):
			return
		buttons[target.get_meta("action")] = target
	if not require(buttons.size() == 5 and buttons.has("buildings") and buttons.has("markers")
			and buttons.has("infrastructure") and buttons.has("floor") and buttons.has("travel"),
			"The package must expose the map switches, the floor mode switch and a return control"):
		return
	# Bridges and rail from OpenStreetMap: decks stand above the ground beneath them.
	var infrastructure: MeshInstance3D = world.map_view.infrastructure
	if not require(infrastructure.mesh != null and infrastructure.mesh.get_faces().size() > 10000,
			"Relocated infrastructure data did not load"):
		return
	buttons.infrastructure.pointer_event(PointerEvent.new(2))
	if not require(not infrastructure.visible, "A pointer press did not toggle infrastructure"):
		return
	buttons.infrastructure.pointer_event(PointerEvent.new(2))
	# Floor mode hides the table, spans the map wall to wall and makes the relief walkable.
	buttons.floor.pointer_event(PointerEvent.new(2))
	var map_view: Node3D = world.map_view
	if not require(world.floor_mode and not world.table.visible and map_view.scale.x > 2.5
			and map_view.walkable.collision_layer == 1, "Floor mode did not lay the map on the floor"):
		return
	await physics_frame
	await physics_frame
	var probe: Vector3 = world.to_global(Vector3(0, 3, 0))
	var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(probe, probe + world.global_basis.y * -6.0, 1))
	var expected: Vector3 = map_view.to_global(Vector3(0, map_view.surface_y(0, 0), 0))
	if not require(hit.get("collider") == map_view.walkable and hit.position.distance_to(expected) < 0.02,
			"The floor map relief is not walkable under a host transform"):
		return
	buttons.floor.pointer_event(PointerEvent.new(2))
	if not require(not world.floor_mode and world.table.visible and map_view.walkable.collision_layer == 0,
			"Table mode did not restore the table map"):
		return
	buttons.buildings.pointer_event(PointerEvent.new(0))
	if not require(world.map_view.buildings.visible, "Hover activated the buildings switch"):
		return
	buttons.buildings.pointer_event(PointerEvent.new(2))
	if not require(not world.map_view.buildings.visible, "A pointer press did not toggle buildings"):
		return
	world.portal_requested.connect(func(): returns += 1)
	buttons.travel.pointer_event(PointerEvent.new(2))
	buttons.travel.pointer_event(PointerEvent.new(3))
	if not require(returns == 1, "The host did not receive exactly one local return request"):
		return
	print("Relocated world package: PASS")
	quit()
