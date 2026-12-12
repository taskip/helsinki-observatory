extends CharacterBody3D

const WALK_SPEED := 1.6
const RUN_SPEED := 3.6
const ACCELERATION := 14.0
const LOOK_SENSITIVITY := 0.0025
const REACH := 2.6
const SOLID_AND_UI := 1 | (1 << 22)

@onready var camera: Camera3D = $Camera3D

func move(delta: float, allow_input: bool) -> void:
	var axes := Input.get_vector("walk_left", "walk_right", "walk_forward", "walk_back") if allow_input else Vector2.ZERO
	var direction := global_basis * Vector3(axes.x, 0, axes.y)
	var speed := RUN_SPEED if Input.is_action_pressed("run") else WALK_SPEED
	velocity.x = move_toward(velocity.x, direction.x * speed, ACCELERATION * delta) if allow_input else 0.0
	velocity.z = move_toward(velocity.z, direction.z * speed, ACCELERATION * delta) if allow_input else 0.0
	velocity.y = 0.0 if is_on_floor() else velocity.y - 9.8 * delta
	move_and_slide()

func look(motion: Vector2) -> void:
	rotate_y(-motion.x * LOOK_SENSITIVITY)
	camera.rotation.x = clampf(camera.rotation.x - motion.y * LOOK_SENSITIVITY, -1.48, 1.48)

func place(marker: Vector3, yaw := 0.0) -> void:
	global_position = marker
	rotation.y = yaw
	camera.rotation.x = 0.0
	velocity = Vector3.ZERO
	reset_physics_interpolation()

func feet_position() -> Vector3:
	return global_position

func target() -> Object:
	var ray := PhysicsRayQueryParameters3D.create(
		camera.global_position, camera.global_position - camera.global_basis.z * REACH,
		SOLID_AND_UI, [get_rid()]
	)
	return get_world_3d().direct_space_state.intersect_ray(ray).get("collider")
