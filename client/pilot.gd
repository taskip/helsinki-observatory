extends Node3D

const SCHOOL = preload("res://client/school_fixture.gd")
const WSL_TRANSPORT = preload("res://client/wsl_transport.gd")
const OBSERVATORY = preload("res://worlds/helsinki/observatory.tscn")
const INSTALLED := {
	"helsinki-observatory@0.1.0": {
		"world": "helsinki-observatory",
		"scene": OBSERVATORY,
		"entries": {"main": "Main"},
	},
	"helsinki-transportation-observatory@0.1.0": {
		"world": WSL_TRANSPORT.WORLD,
		"scene": OBSERVATORY,
		"entries": {"main": "Main"},
	}
}
const SESSION_ROUTE := "/v1/sessions"
const SCHOOL_START := Vector3(0, 0.05, 3.8)
const SCHOOL_RETURN := Vector3(0, 0.05, -2.35)
const DESTINATION_OFFSET := Vector3(24, 0, 0)
var origin := "http://127.0.0.1:8790"
var entry_point := "main"
var active_world := "school"
var travelling := false
var epoch := 0
var session := {}
var school: Node3D
var destination: Node3D
var lease_deadline := 0
var next_heartbeat := 0
var heartbeat_busy := false
var mouse_captured := true
var interaction := ""
var use_wsl := false
var transport: WSL_TRANSPORT
var heartbeat_interval := 10_000
var heartbeat_degraded := false
var xr_active := false
var shown_status := ""

@onready var player = $Player
@onready var camera: Camera3D = $Player/Camera3D
@onready var title: Label = $Interface/Controls/Title
@onready var status: Label = $Interface/Controls/Status
@onready var fade: ColorRect = $Interface/Fade
@onready var crosshair: Label = $Interface/Crosshair
@onready var hint: Label = $Interface/Hint
@onready var menu: Control = $Interface/Menu
@onready var return_button: Button = $Interface/Menu/Options/Return

func _ready() -> void:
	use_wsl = "--wsl" in OS.get_cmdline_user_args()
	start_xr()
	if use_wsl:
		origin = "http://127.0.0.1:8820"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--gateway="):
			origin = arg.trim_prefix("--gateway=")
	school = SCHOOL.new()
	$ActiveWorld.add_child(school)
	school.portal_requested.connect(enter, CONNECT_DEFERRED)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-54, -24, 0)
	light.light_energy = 1.15
	add_child(light)
	var world_environment := WorldEnvironment.new()
	world_environment.environment = Environment.new()
	world_environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world_environment.environment.ambient_light_color = Color("#c7dbef")
	world_environment.environment.ambient_light_energy = 0.65
	add_child(world_environment)
	show_school(SCHOOL_START)
	$Interface/Menu/Options/Resume.pressed.connect(close_menu)
	return_button.pressed.connect(func():
		close_menu()
		return_to_school()
	)
	set_mouse_capture(true)
	update_controls()

# Same decision as the school: use OpenXR unless --desktop was passed or the display is headless.
# Without a running OpenXR runtime the desktop player stays in place.
func start_xr() -> void:
	if "--desktop" in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	var xr := XRServer.find_interface("OpenXR")
	if xr == null or not (xr.is_initialized() or xr.initialize()):
		push_warning("OpenXR unavailable. Desktop mode only; start the headset runtime and restart for VR.")
		return
	get_viewport().use_xr = true
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.physics_ticks_per_second = 90
	install_xr_rig()
	print("Helsinki Observatory: OpenXR active")

# Replace the desktop player with the XR Tools rig. Separate from start_xr() so the rig's
# travel, door and return wiring can be exercised without a headset.
func install_xr_rig() -> void:
	xr_active = true
	var desktop_player: Node3D = player
	player = load("res://client/xr_player.tscn").instantiate()
	add_child(player)
	camera = player.camera
	desktop_player.queue_free()
	player.used.connect(func(target: Node3D):
		var room = school if active_world == "school" else destination
		if is_instance_valid(room) and not travelling and room.is_ancestor_of(target):
			room.toggle_door(player.feet_position())
	)
	player.return_requested.connect(func():
		if active_world != "school" or travelling:
			return_to_school()
	)

func update_controls() -> void:
	return_button.disabled = not travelling and active_world == "school"
	crosshair.visible = mouse_captured and not travelling and not xr_active

func show_school(spawn: Vector3) -> void:
	school.show()
	player.place(spawn)
	title.text = "School portal fixture"

func set_mouse_capture(captured: bool) -> void:
	mouse_captured = captured
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE
	interaction = ""
	update_controls()

func close_menu() -> void:
	menu.hide()
	set_mouse_capture(true)

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.physical_keycode:
		KEY_TAB:
			if menu.visible:
				close_menu()
			else:
				menu.show()
				set_mouse_capture(false)
			get_viewport().set_input_as_handled()
		KEY_ESCAPE:
			if event.shift_pressed:
				get_tree().quit()
			elif menu.visible:
				close_menu()
			else:
				set_mouse_capture(false)
			get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if menu.visible:
		return
	if not mouse_captured:
		if event.is_action_pressed("press_target"):
			set_mouse_capture(true)
		return
	if travelling:
		return
	if event is InputEventMouseMotion:
		player.look(event.screen_relative)
	elif event.is_action_pressed("world_action"):
		interaction = "use"
	elif event.is_action_pressed("press_target"):
		interaction = "press"

func _physics_process(delta: float) -> void:
	var playing := (mouse_captured or xr_active) and not travelling and not menu.visible
	var previous: Vector3 = player.feet_position()
	player.move(delta, playing)
	var room = school if active_world == "school" else destination
	if not playing or not is_instance_valid(room):
		hint.text = "" if travelling or menu.visible else "Click to capture mouse   ·   Tab menu"
		return
	var target: Object = player.target()
	var action: String = target.get_meta("action", "") if is_instance_valid(target) else ""
	match action:
		"door":
			hint.text = "E   %s door" % ("Close" if room.door_open else "Open")
			if interaction == "use":
				room.toggle_door(player.feet_position())
		"travel":
			hint.text = "Click   %s" % ("Visit Helsinki Observatory" if room == school else "Return to school")
		"markers":
			hint.text = "Click   Toggle sample transit markers"
		"buildings":
			hint.text = "Click   Toggle building footprints"
		_:
			hint.text = "WASD walk   ·   Shift run   ·   Tab menu"
	if interaction == "press" and is_instance_valid(target) and target.has_method("activate"):
		interaction = ""
		target.activate()
		return
	interaction = ""
	if not travelling and is_instance_valid(room) and room.crossed(previous, player.feet_position()):
		use_portal()

func use_portal() -> void:
	if active_world == "school":
		enter()
	else:
		return_to_school()

func valid_origin() -> bool:
	var pattern := RegEx.create_from_string("^http://127\\.0\\.0\\.1:([1-9][0-9]{0,4})$")
	var match_result := pattern.search(origin)
	return match_result != null and int(match_result.get_string(1)) <= 65535

func wire(method: int, route: String, payload := {}, token := "", session_id := "") -> Dictionary:
	var request := HTTPRequest.new()
	request.timeout = 3.0
	request.body_size_limit = 16_384
	request.max_redirects = 0
	add_child(request)
	var headers := PackedStringArray(["Content-Type: application/json"])
	if not token.is_empty():
		headers.append("Authorization: Bearer " + token)
	if not session_id.is_empty():
		headers.append("X-Session-Id: " + session_id)
	var body := JSON.stringify(payload) if method == HTTPClient.METHOD_POST else ""
	if request.request(origin + route, headers, method, body) != OK:
		request.queue_free()
		return {}
	var response: Array = await request.request_completed
	request.queue_free()
	if response[0] != HTTPRequest.RESULT_SUCCESS or response[1] < 200 or response[1] >= 300:
		return {}
	var decoded: Variant = JSON.parse_string(response[3].get_string_from_utf8())
	return decoded if decoded is Dictionary else {}

func installed_package(manifest: Dictionary) -> Dictionary:
	var content: Variant = manifest.get("content")
	var services: Variant = manifest.get("services")
	var entries: Variant = manifest.get("entryPoints")
	var billing: Variant = manifest.get("billing")
	if manifest.get("protocolVersion") != "0.1" or not content is Dictionary or not entries is Array:
		return {}
	if not billing is Dictionary or billing.get("mode") != "free":
		return {}
	if not services is Dictionary or services.get("sessions") != SESSION_ROUTE:
		return {}
	if content.get("delivery") != "preinstalled":
		return {}
	var id: Variant = content.get("packageId")
	var version: Variant = content.get("packageVersion")
	if not id is String or not version is String:
		return {}
	var package: Dictionary = INSTALLED.get(id + "@" + version, {})
	if package.is_empty() or package.world != manifest.get("worldId") or not package.entries.has(entry_point):
		return {}
	if use_wsl != (package.world == WSL_TRANSPORT.WORLD) or (use_wsl and services.get("events") != "/v1/events"):
		return {}
	for item in entries:
		if item is Dictionary and item.get("id") == entry_point:
			return package
	return {}

func valid_session(receipt: Dictionary) -> bool:
	var id: Variant = receipt.get("sessionId")
	var token: Variant = receipt.get("token")
	var pending: bool = receipt.get("phase") == "pending"
	if use_wsl:
		var interval: Variant = receipt.get("heartbeatSeconds")
		pending = duration_ms(receipt.get("leaseSeconds")) > 0 and duration_ms(interval) > 0
	return (pending and id is String and token is String
		and RegEx.create_from_string("^[a-f0-9-]{36}$").search(id) != null
		and RegEx.create_from_string("^[A-Za-z0-9_-]{43}$").search(token) != null)

func session_route(receipt: Dictionary) -> String:
	return SESSION_ROUTE + "/" + receipt.sessionId

# The launch environment wins. When running from source (launcher or editor), fall back to the
# ignored project .env so the WSL development token need not be entered on every run.
func admission_token() -> String:
	var token := OS.get_environment("OBS_ADMISSION_TOKEN")
	if token.is_empty() and not OS.has_feature("template"):
		token = dotenv_value("res://.env", "OBS_ADMISSION_TOKEN")
	return token

static func dotenv_value(path: String, key: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var value := ""
	for raw in file.get_as_text().split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("export "):
			line = line.trim_prefix("export ").strip_edges()
		var separator := line.find("=")
		if line.begins_with("#") or separator < 0 or line.left(separator).strip_edges() != key:
			continue
		value = line.substr(separator + 1).strip_edges()
		if value.length() >= 2 and value[0] == value[-1] and (value[0] == "\"" or value[0] == "'"):
			value = value.substr(1, value.length() - 2)
	return value

func enter() -> void:
	if travelling or active_world != "school":
		return
	if not valid_origin():
		status.text = "The fixture gateway must use an explicit IPv4 loopback port."
		return
	var admission := admission_token() if use_wsl else ""
	if use_wsl and (admission.length() < 24 or admission.length() > 512
			or RegEx.create_from_string("^[A-Za-z0-9._~+/-]+=*$").search(admission) == null):
		status.text = "Set the WSL admission token in the private launch environment."
		return
	travelling = true
	epoch += 1
	var attempt := epoch
	update_controls()
	status.text = "Discovering the destination…"
	var manifest := await wire(HTTPClient.METHOD_GET, "/.well-known/spatial-world.json")
	if attempt != epoch:
		return
	var package := installed_package(manifest)
	if package.is_empty():
		restore("Gateway unavailable or destination package incompatible.")
		return
	var request := {
		"entryPoint": entry_point, "packageVersion": manifest.content.packageVersion,
	}
	if use_wsl:
		request["packageId"] = manifest.content.packageId
	var prepared := await wire(HTTPClient.METHOD_POST, SESSION_ROUTE, request, admission)
	if attempt != epoch:
		if valid_session(prepared):
			release(prepared)
		return
	if not valid_session(prepared):
		restore("The destination could not reserve a session.")
		return
	session = prepared
	heartbeat_interval = duration_ms(prepared.get("heartbeatSeconds")) if use_wsl else 10_000
	fade.show()
	school.hide()
	destination = package.scene.instantiate()
	$ActiveWorld.add_child(destination)
	destination.position = DESTINATION_OFFSET
	destination.show_demo_markers(not use_wsl)
	destination.portal_requested.connect(return_to_school, CONNECT_DEFERRED)
	var marker := destination.get_node_or_null(package.entries[entry_point]) as Marker3D
	if marker == null:
		restore("The installed room is missing its arrival marker.")
		return
	player.place(marker.global_position, marker.global_rotation.y)
	var sent := Time.get_ticks_msec()
	var committed := await wire(HTTPClient.METHOD_POST, session_route(prepared) + "/commit", {}, prepared.token)
	if attempt != epoch:
		return
	if not accept_lease(committed, sent):
		restore("Arrival was not confirmed. You are back at school.")
		return
	active_world = "helsinki-observatory"
	travelling = false
	title.text = "Helsinki Transportation Observatory"
	if use_wsl:
		transport = WSL_TRANSPORT.new()
		transport.origin = origin
		transport.receipt = prepared
		load_wsl_route(attempt, prepared)
	update_status(committed)
	fade.hide()
	update_controls()

func duration_ms(seconds: Variant) -> int:
	if (seconds is float or seconds is int) and seconds > 0 and seconds <= 30:
		return int(seconds * 1000)
	return 0

func accept_lease(response: Dictionary, sent: int, renewal := false) -> bool:
	var lease: Variant = response.get("leaseMs")
	if use_wsl:
		if not renewal and response.get("state") != "active":
			return false
		lease = duration_ms(response.get("leaseSeconds"))
	elif response.get("phase") != "committed" or not (lease is float or lease is int):
		return false
	if lease <= 0 or lease > 30_000 or sent + int(lease) <= Time.get_ticks_msec():
		return false
	lease_deadline = sent + int(lease)
	next_heartbeat = sent + mini(heartbeat_interval, int(lease / 3))
	return true

func update_status(response: Dictionary) -> void:
	if use_wsl:
		if heartbeat_degraded:
			status.text = "WSL lease renewal unavailable · local return is available"
		elif transport.snapshot:
			status.text = "WSL · synthetic tram feed · update %d" % transport.transport_sequence
		else:
			status.text = "WSL · waiting for a synthetic transport snapshot"
	else:
		status.text = "Synthetic feed active · observation %d" % int(response.get("observation", 0))

func load_wsl_route(attempt: int, receipt: Dictionary) -> void:
	var shape := await wire(HTTPClient.METHOD_GET, "/v1/journeys/demo-journey/shape", {}, receipt.token, receipt.sessionId)
	if attempt == epoch and shape.get("source") == "fixture" and shape.get("id") == "demo-journey":
		destination.set_journey_shape(shape.get("coordinates"))

func _process(_delta: float) -> void:
	if xr_active:
		mirror_interface()
	if active_world == "school":
		return
	var now := Time.get_ticks_msec()
	if now >= lease_deadline:
		restore("The observatory lease expired. You are back at school.")
		return
	if transport != null:
		transport.pump()
		destination.set_vehicle(transport.vehicle)
		update_status({})
	if now >= next_heartbeat and not heartbeat_busy:
		heartbeat()

# The 2D overlay is not visible in the headset: mirror the fade and status into the XR rig.
# Counters are ignored so a ticking feed does not keep the status line in view.
func mirror_interface() -> void:
	player.set_fade(fade.visible)
	var kind := RegEx.create_from_string("[0-9]+").sub(status.text, "#", true)
	if kind != shown_status:
		shown_status = kind
		player.show_status(status.text)

func heartbeat() -> void:
	heartbeat_busy = true
	var attempt := epoch
	var sent := Time.get_ticks_msec()
	var response := await wire(HTTPClient.METHOD_POST, session_route(session) + "/heartbeat", {}, session.token)
	if attempt != epoch:
		return
	heartbeat_busy = false
	heartbeat_degraded = not accept_lease(response, sent, true)
	if not heartbeat_degraded:
		update_status(response)
	else:
		status.text = "Gateway unavailable · local return is available"
		next_heartbeat = Time.get_ticks_msec() + 1_000

func release(receipt: Dictionary) -> void:
	await wire(HTTPClient.METHOD_DELETE, session_route(receipt), {}, receipt.token)

func return_to_school() -> void:
	restore("Returned to school.")

func restore(message: String) -> void:
	epoch += 1
	var old_session := session
	session = {}
	travelling = false
	heartbeat_busy = false
	heartbeat_degraded = false
	if transport != null:
		transport.close()
		transport = null
	active_world = "school"
	if is_instance_valid(destination):
		destination.hide()
		destination.queue_free()
		destination = null
	show_school(SCHOOL_RETURN)
	fade.hide()
	status.text = message
	update_controls()
	if not old_session.is_empty():
		release(old_session)
