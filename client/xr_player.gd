extends XROrigin3D
## Standalone OpenXR rig with the same XR Tools setup as the school's XRPlayer.
## Exposes the desktop player's interface so the pilot can drive either one.

signal used(target: Node3D)
signal return_requested

const POINTER_PRESSED := 2 # XRToolsPointerEvent.Type.PRESSED
const STATUS_SECONDS := 5.0

@onready var camera: XRCamera3D = $XRCamera3D
@onready var body = $PlayerBody # XRToolsPlayerBody
var velocity := Vector3.ZERO
var _fade: MeshInstance3D
var _status: Label3D
var _status_until := 0.0

func _ready() -> void:
	for pointer in [$LeftController/Pointer, $RightController/Pointer]:
		pointer.pointing_event.connect(_on_pointing_event)
	for controller in [$LeftController, $RightController]:
		controller.button_pressed.connect(_on_button_pressed)
	# A small inward-facing black sphere around the head stands in for the 2D fade overlay.
	_fade = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.25
	sphere.height = 0.5
	sphere.flip_faces = true
	var black := StandardMaterial3D.new()
	black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	black.albedo_color = Color.BLACK
	black.no_depth_test = true
	black.render_priority = 100
	sphere.material = black
	_fade.mesh = sphere
	_fade.visible = false
	camera.add_child(_fade)
	# Head-locked status line, shown briefly whenever the travel status changes.
	_status = Label3D.new()
	_status.position = Vector3(0, -0.32, -1.4)
	_status.pixel_size = 0.0012
	_status.font_size = 36
	_status.outline_size = 8
	_status.no_depth_test = true
	_status.render_priority = 101
	_status.width = 900
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.visible = false
	camera.add_child(_status)

func _process(_delta: float) -> void:
	if _status.visible and Time.get_ticks_msec() / 1000.0 > _status_until:
		_status.visible = false

func place(marker: Vector3, yaw := 0.0) -> void:
	body.teleport(Transform3D(Basis(Vector3.UP, yaw), marker))
	body.velocity = Vector3.ZERO

func feet_position() -> Vector3:
	return body.global_position

func move(_delta: float, allow_input: bool) -> void:
	$LeftController/MovementDirect.enabled = allow_input
	$RightController/MovementTurn.enabled = allow_input

func look(_motion: Vector2) -> void:
	pass

# Desktop aiming has no headset equivalent; pointers deliver presses directly.
func target() -> Object:
	return null

func set_fade(faded: bool) -> void:
	_fade.visible = faded

func show_status(text: String) -> void:
	_status.text = text
	_status.visible = not text.is_empty()
	_status_until = Time.get_ticks_msec() / 1000.0 + STATUS_SECONDS

func _on_pointing_event(event) -> void:
	# Panels receive pointer_event themselves; doors are plain static bodies, so report those.
	if event.event_type == POINTER_PRESSED and is_instance_valid(event.target) \
			and event.target.get_meta("action", "") == "door":
		used.emit(event.target)

func _on_button_pressed(button: String) -> void:
	if button == "by_button":
		return_requested.emit()
