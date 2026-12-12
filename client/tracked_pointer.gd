@tool
extends XRToolsFunctionPointer
## Use XR Tools' normal aim/raycast/input path, gated by real tracking.
## While the ray rests on a pointable UI surface the sibling XR Tools hand
## ("Marker") switches to the vendored index-finger pointing pose.
const UI_LAYER := 1 << 22 # Physics layer 23 "UI Objects"
const POINT_LEFT := preload("res://addons/godot-xr-tools/hands/poses/pose_point_left.tres")
const POINT_RIGHT := preload("res://addons/godot-xr-tools/hands/poses/pose_point_right.tres")
const POINT_PRIORITY := 10
var _pointing := false

func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var tracked := _controller != null and _controller.get_is_active() and _controller.get_has_tracking_data()
	if enabled and not tracked and is_instance_valid(target):
		# Release outside the panel so tracking loss cannot activate a hovered tile.
		var outside := target.global_position+target.global_basis.x*1000.0
		XRToolsPointerEvent.moved(self,target,outside,last_collided_at)
		XRToolsPointerEvent.released(self,target,outside)
		XRToolsPointerEvent.exited(self,target,last_collided_at)
		target = null
		last_target = null
	enabled = tracked
	super._process(delta)
	if not tracked:
		$Laser.visible = false
		$Target.visible = false
	_update_hand_pose(tracked)

func _update_hand_pose(tracked: bool) -> void:
	var hand = get_parent().get_node_or_null("Marker") # XRToolsHand; untyped for its methods
	if hand == null or not hand.has_method("add_pose_override"): return
	var on_ui := tracked and is_instance_valid(target) and target is CollisionObject3D \
		and ((target as CollisionObject3D).collision_layer & UI_LAYER) != 0
	if on_ui == _pointing: return
	_pointing = on_ui
	if on_ui:
		var left := _controller != null and _controller.tracker == &"left_hand"
		hand.add_pose_override(self,POINT_PRIORITY,POINT_LEFT if left else POINT_RIGHT)
	else:
		hand.remove_pose_override(self)
