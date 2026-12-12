extends "../worlds/helsinki/room.gd"

func _ready() -> void:
	box(Vector3(0, -0.10, 0), Vector3(10, 0.2, 12), Color("#5f625e"), true)
	box(Vector3(0, 1.55, -5.8), Vector3(10, 3.2, 0.22), Color("#8d826e"), true)
	box(Vector3(0, 1.55, 5.85), Vector3(10, 3.2, 0.22), Color("#8d826e"), true)
	for side in [-1, 1]:
		box(Vector3(side * 4.9, 1.55, 0), Vector3(0.22, 3.2, 12), Color("#75695a"), true)
		box(Vector3(side * 2.3, 0.43, -1.6), Vector3(1.7, 0.86, 0.78), Color("#674f37"), true)
	portal(Vector3(0, 0, -4.95), AMBER, "HELSINKI OBSERVATORY")
