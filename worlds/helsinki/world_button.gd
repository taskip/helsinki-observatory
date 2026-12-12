extends StaticBody3D

signal activated

# XRToolsPointerEvent.Type.PRESSED in the school's vendored XR Tools.
# Accept the host event without importing the addon into this package.
const TRIGGER_PRESSED := 2

func _ready() -> void:
	add_to_group("pointer_body3d")

func pointer_event(event: Object) -> void:
	if event.get("event_type") == TRIGGER_PRESSED:
		activate()

func activate() -> void:
	activated.emit()
