extends XRController3D
## Never leave a controller marker floating at a stale tracking pose.

func _ready() -> void:
	$Marker.visible = false

func _process(_delta: float) -> void:
	$Marker.visible = get_is_active() and get_has_tracking_data()
