extends SceneTree
# Exercises the XR Tools rig wiring without a headset: run headless with --xr-mode off.

class FakePress extends RefCounted:
	var event_type := 2 # XRToolsPointerEvent.Type.PRESSED
	var target: Node3D

func _initialize() -> void:
	run.call_deferred()

func door_of(room: Node) -> Node3D:
	for body in room.find_children("*", "StaticBody3D", true, false):
		if body.get_meta("action", "") == "door":
			return body
	return null

func fail(message: String) -> void:
	push_error("RIG " + message)
	quit(1)

func run() -> void:
	var pilot = load("res://client/pilot.tscn").instantiate()
	root.add_child(pilot)
	await process_frame
	pilot.install_xr_rig()
	pilot.show_school(pilot.SCHOOL_START)
	for i in 30:
		await physics_frame
	var feet: Vector3 = pilot.player.feet_position()
	print("RIG rig=", pilot.player.name, " camera=", pilot.camera.get_class(), " school feet=", feet)
	if feet.distance_to(pilot.SCHOOL_START) > 0.2:
		return fail("Rig did not stand at the school start")
	# Trigger on the school door opens it.
	var press := FakePress.new()
	press.target = door_of(pilot.school)
	pilot.player._on_pointing_event(press)
	if not pilot.school.door_open:
		return fail("Pointer press did not open the school door")
	print("RIG door opened by pointer")
	pilot.player.move(0.0, false)
	var gated: bool = not pilot.player.get_node("LeftController/MovementDirect").enabled
	pilot.player.move(0.0, true)
	if not gated or not pilot.player.get_node("LeftController/MovementDirect").enabled:
		return fail("Movement gating did not follow the pilot")
	await pilot.enter()
	if pilot.active_world != "helsinki-observatory":
		return fail("Travel failed: " + pilot.status.text)
	for i in 10:
		await physics_frame
	var marker: Node3D = pilot.destination.get_node("Main")
	var offset: Vector3 = pilot.player.feet_position() - marker.global_position
	await process_frame
	var label: Label3D = pilot.player._status
	print("RIG arrival offset=", offset, " fade=", pilot.player._fade.visible, " status_label=", label.visible, " '", label.text, "'")
	if Vector2(offset.x, offset.z).length() > 0.2 or absf(offset.y) > 0.1 or pilot.player._fade.visible or not label.visible:
		return fail("Arrival placement or headset overlay mirroring was wrong")
	# Trigger on the observatory return door opens it too.
	press.target = door_of(pilot.destination)
	pilot.player._on_pointing_event(press)
	if not pilot.destination.door_open:
		return fail("Pointer press did not open the return door")
	pilot.player.return_requested.emit()
	for i in 10:
		await physics_frame
	feet = pilot.player.feet_position()
	print("RIG after B/Y world=", pilot.active_world, " status='", pilot.status.text, "' feet=", feet)
	if pilot.active_world != "school" or feet.distance_to(pilot.SCHOOL_RETURN) > 0.2:
		return fail("B/Y did not return to the school")
	await create_timer(0.3).timeout
	print("RIG PASS")
	quit()
