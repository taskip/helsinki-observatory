extends SceneTree

const PILOT = preload("res://client/pilot.tscn")

func _initialize() -> void:
	run.call_deferred()

func check(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition

func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)

func click(pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	Input.parse_input_event(event)

func frames(count: int) -> void:
	for index in range(count):
		await physics_frame

func wait_for_world(pilot: Node, world: String) -> bool:
	var deadline := Time.get_ticks_msec() + 4_000
	while Time.get_ticks_msec() < deadline and pilot.active_world != world:
		await process_frame
	return pilot.active_world == world

# Aim at a switch on the back-wall map panel, offset from its centre along X, and click it.
func press_wall_switch(pilot: Node, room: Node3D, offset: float) -> bool:
	var face: float = -room.DEPTH / 2.0 + room.WALL + 0.07
	var spot := Vector3(room.PANEL_X + offset, room.PANEL_HEIGHT, face)
	pilot.player.place(room.to_global(Vector3(spot.x, 0.05, face + 1.5)))
	pilot.camera.look_at(room.to_global(spot))
	await frames(4)
	click(true)
	# Building the arrival scene can leave physics catching up for a few frames;
	# wait for an idle frame so the click is delivered before counting physics ticks.
	await process_frame
	await process_frame
	await frames(4)
	click(false)
	return true

func play_desktop(pilot: Node) -> bool:
	await frames(5)
	key(KEY_W, true)
	await frames(10)
	if not check(is_equal_approx(pilot.player.velocity.z, -1.6), "W did not reach the school walking pace"):
		return false
	key(KEY_SHIFT, true)
	await frames(12)
	if not check(is_equal_approx(pilot.player.velocity.z, -3.6), "Shift did not reach the school running pace"):
		return false
	key(KEY_SHIFT, false)
	key(KEY_TAB, true)
	await frames(5)
	if not check(pilot.menu.visible and not pilot.mouse_captured and is_zero_approx(pilot.player.velocity.z), "Tab did not free the mouse and stop movement"):
		return false
	key(KEY_W, false)
	key(KEY_TAB, false)
	key(KEY_ESCAPE, true)
	await frames(3)
	if not check(not pilot.menu.visible and pilot.mouse_captured, "Esc did not close the menu and restore mouse look"):
		return false
	key(KEY_ESCAPE, false)
	key(KEY_ESCAPE, true)
	await frames(3)
	if not check(not pilot.mouse_captured, "Esc did not release the mouse during play"):
		return false
	key(KEY_ESCAPE, false)
	click(true)
	await frames(3)
	click(false)
	if not check(pilot.mouse_captured, "Click did not capture the mouse"):
		return false
	var motion := InputEventMouseMotion.new()
	motion.screen_relative = Vector2(70, 32)
	Input.parse_input_event(motion)
	await frames(3)
	if not check(pilot.player.rotation.y < -0.1 and pilot.camera.rotation.x < -0.05, "Mouse motion did not turn the player and camera"):
		return false
	pilot.player.place(Vector3(0, 0.05, -4.1))
	key(KEY_W, true)
	await frames(25)
	key(KEY_W, false)
	if not check(not pilot.school.door_open and pilot.player.position.z > -4.85, "The closed door did not stop movement"):
		return false
	pilot.player.place(Vector3(0, 0.05, -3.6))
	await frames(3)
	key(KEY_E, true)
	await frames(3)
	key(KEY_E, false)
	if not check(pilot.school.door_open, "E did not open the targeted door"):
		return false
	key(KEY_W, true)
	await frames(65)
	key(KEY_W, false)
	if not check(await wait_for_world(pilot, "helsinki-observatory"), "Walking through the doorway did not visit Helsinki"):
		return false
	var room: Node3D = pilot.destination
	if not check(room.map_view.buildings.mesh.get_faces().size() > 20000, "City footprints did not produce the district mesh"):
		return false
	# The table is walk-through: walking from the arrival marker crosses straight into the map.
	pilot.player.place(room.to_global(Vector3(0, 0.05, 2.6)))
	key(KEY_W, true)
	await frames(60)
	key(KEY_W, false)
	if not check(room.to_local(pilot.player.feet_position()).z < 1.5, "The table still blocks the player"):
		return false
	if not await press_wall_switch(pilot, room, 0.0):
		return false
	if not check(not room.map_view.overlays.visible, "Left click did not operate the map panel"):
		return false
	if not await press_wall_switch(pilot, room, room.PANEL_SPACING):
		return false
	if not check(room.floor_mode, "The floor switch did not lay the map on the floor"):
		return false
	# Drop onto the highest relief of the floor map and stand on it.
	var top := Vector3.ZERO
	for x in range(-36, 37, 2):
		for z in range(-27, 28, 2):
			var point := Vector3(x * 0.1, 0, z * 0.1)
			point.y = room.map_view.surface_y(point.x, point.z)
			if point.y > top.y:
				top = point
	var summit: Vector3 = room.map_view.to_global(top)
	pilot.player.place(summit + Vector3(0, 0.4, 0))
	await frames(60)
	var standing: Vector3 = pilot.player.feet_position()
	if not check(summit.y > 0.15 and absf(standing.y - summit.y) < 0.05,
			"The player did not stand on the floor map relief (%.3f vs %.3f)" % [standing.y, summit.y]):
		return false
	if not await press_wall_switch(pilot, room, room.PANEL_SPACING):
		return false
	if not check(not room.floor_mode and room.table.visible, "The table map did not come back"):
		return false
	pilot.player.place(room.to_global(Vector3(-5.02, 0.05, -9.3)))
	await frames(4)
	click(true)
	await process_frame
	await process_frame
	await frames(4)
	click(false)
	return check(pilot.active_world == "school" and pilot.status.text == "Returned to school.", "Return panel did not restore school")

func run() -> void:
	var pilot := PILOT.instantiate()
	root.add_child(pilot)
	var options := OS.get_cmdline_user_args()
	var camera_id: int = pilot.camera.get_instance_id()
	if "--normal" in options:
		if not await play_desktop(pilot):
			return
	else:
		await pilot.enter()
		if "--rollback" in options:
			if not check(pilot.status.text.begins_with("Arrival was not confirmed"), "Expected commit failure and rollback"):
				return
		elif "--incompatible" in options:
			if not check(pilot.status.text.contains("package incompatible"), "Expected incompatible manifest rejection"):
				return
		else:
			if not check(pilot.active_world == "helsinki-observatory" and not pilot.school.visible, "Destination did not become active"):
				return
			# The test server closes immediately after returning the commit response.
			await create_timer(0.15).timeout
			pilot.return_to_school()
			if not check(pilot.status.text == "Returned to school.", "Return waited for remote acknowledgement"):
				return
	if not check(pilot.active_world == "school" and pilot.school.visible and pilot.destination == null, "School context was not restored"):
		return
	if not check(pilot.camera.get_instance_id() == camera_id and not pilot.fade.visible, "Camera or transition overlay changed unexpectedly"):
		return
	# Allow the best-effort DELETE to reach a reachable gateway.
	await create_timer(0.25).timeout
	print("Travel fixture: PASS")
	quit()
