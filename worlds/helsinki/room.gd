extends Node3D

const STEEL := Color("#27353f")
const FLOOR := Color("#35454e")
const AMBER := Color("#efbb61")
const AQUA := Color("#72d8d0")
const STATIC_WORLD := 1
const UI_LAYER := 1 << 22
const WORLD_BUTTON = preload("world_button.gd")

signal portal_requested

var doorway := Vector3.ZERO
var door_open := false
var hinge: Node3D

func box(at: Vector3, size: Vector3, color: Color, solid := false) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.84
	mesh.material = material
	item.mesh = mesh
	item.position = at
	add_child(item)
	if solid:
		collider(item, size, STATIC_WORLD)
	return item

func collider(item: Node3D, size: Vector3, layer: int, action := "") -> StaticBody3D:
	var body := StaticBody3D.new() if layer != UI_LAYER else WORLD_BUTTON.new()
	body.collision_layer = layer
	body.collision_mask = 0
	if not action.is_empty():
		body.set_meta("action", action)
	var shape := CollisionShape3D.new()
	var bounds := BoxShape3D.new()
	bounds.size = size
	shape.shape = bounds
	item.add_child(body)
	body.add_child(shape)
	return body

func sign_at(at: Vector3, wording: String, color: Color, size := 55) -> Label3D:
	var sign := Label3D.new()
	sign.position = at
	sign.text = wording
	sign.font_size = size
	sign.pixel_size = 0.003
	sign.modulate = color
	sign.outline_size = 3
	add_child(sign)
	return sign

func portal(at: Vector3, color: Color, wording: String) -> void:
	doorway = at
	for side in [-1, 1]:
		box(at + Vector3(side * 0.78, 1.25, 0), Vector3(0.17, 2.5, 0.26), color, true)
	box(at + Vector3(0, 2.5, 0), Vector3(1.73, 0.16, 0.26), color, true)
	sign_at(at + Vector3(0, 2.78, 0.15), wording, color, 41)
	hinge = Node3D.new()
	hinge.position = at + Vector3(-0.69, 0, 0)
	add_child(hinge)
	var leaf := box(Vector3(0.69, 1.19, 0), Vector3(1.38, 2.38, 0.11), STEEL)
	leaf.reparent(hinge, false)
	collider(leaf, Vector3(1.38, 2.38, 0.11), STATIC_WORLD, "door")
	var handle := box(Vector3(1.16, 1.2, 0.11), Vector3(0.19, 0.065, 0.14), color)
	handle.reparent(hinge, false)
	switch_at(at + Vector3(1.18, 1.57, 0.18), color, "travel", "TRAVEL", func(): portal_requested.emit())

# Returns the switch label so a toggle can show its current state.
func switch_at(at: Vector3, color: Color, action: String, wording: String, activate: Callable) -> Label3D:
	var panel := box(at, Vector3(0.4, 0.35, 0.14), color)
	var button := collider(panel, Vector3(0.4, 0.35, 0.14), UI_LAYER, action)
	button.connect("activated", activate)
	return sign_at(at + Vector3(0, 0, 0.08), wording, STEEL, 23)

func toggle_door(player_position: Vector3) -> void:
	# Keep the swing clear of a player standing next to the hinge or in the opening.
	var offset := to_local(player_position) - doorway
	if door_open and absf(offset.x) < 1.02 and absf(offset.z) < 1.65:
		return
	if not door_open and absf(offset.x + 0.69) < 0.38 and offset.z > -0.35 and offset.z < 1.65:
		return
	door_open = not door_open
	hinge.rotation.y = -PI / 2.0 if door_open else 0.0

func crossed(previous: Vector3, current: Vector3) -> bool:
	var before := to_local(previous) - doorway
	var after := to_local(current) - doorway
	return door_open and before.z >= -0.10 and after.z < -0.10 and absf(after.x) < 0.65

