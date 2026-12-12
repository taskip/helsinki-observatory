extends SceneTree

const PILOT = preload("res://client/pilot.tscn")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var pilot := PILOT.instantiate()
	root.add_child(pilot)
	if not pilot.use_wsl:
		push_error("Run this smoke test with --wsl after the argument separator.")
		quit(1)
		return
	await pilot.enter()
	if pilot.active_world != "helsinki-observatory":
		push_error(pilot.status.text)
		quit(1)
		return
	var initial_deadline: int = pilot.lease_deadline
	var deadline := Time.get_ticks_msec() + 14_000
	while Time.get_ticks_msec() < deadline and pilot.active_world == "helsinki-observatory":
		if (pilot.transport.snapshot and pilot.destination.map_view.tram.visible
				and pilot.destination.map_view.route.mesh != null and pilot.lease_deadline > initial_deadline):
			pilot.return_to_school()
			await create_timer(0.35).timeout
			print("WSL transport smoke: PASS (snapshot, map marker, route, renewal, return)")
			quit()
			return
		await process_frame
	pilot.return_to_school()
	await create_timer(0.35).timeout
	push_error("WSL smoke did not observe the feed, route, and renewed lease.")
	quit(1)
