extends RefCounted

const WORLD := "helsinki-transportation-observatory"
const RETRY_MS := 1000
var socket: WebSocketPeer
var origin := ""
var receipt := {}
var next_connect := 0
var started := 0
var sequence := -1
var transport_sequence := -1
var transport_epoch := -1
var vehicle := {}
var snapshot := false

func close() -> void:
	if socket != null:
		socket.close()
	socket = null
	snapshot = false
	vehicle = {}

func retry(now: int) -> void:
	close()
	next_connect = now + RETRY_MS

func connect_socket(now: int) -> void:
	socket = WebSocketPeer.new()
	socket.inbound_buffer_size = 65536
	socket.max_queued_packets = 32
	socket.handshake_headers = PackedStringArray([
		"Authorization: Bearer " + receipt.token, "X-Session-Id: " + receipt.sessionId,
	])
	sequence = -1
	transport_sequence = -1
	transport_epoch = -1
	started = now
	if socket.connect_to_url(origin.replace("http://", "ws://") + "/v1/events") != OK:
		retry(now)

func pump() -> void:
	var now := Time.get_ticks_msec()
	if socket == null:
		if now >= next_connect:
			connect_socket(now)
		return
	socket.poll()
	var state := socket.get_ready_state()
	if state == WebSocketPeer.STATE_CLOSED or (not snapshot and now - started > 3000):
		retry(now)
		return
	while socket.get_available_packet_count() > 0:
		var packet := socket.get_packet()
		if not socket.was_string_packet() or packet.size() > 16384:
			retry(now)
			return
		var event: Variant = JSON.parse_string(packet.get_string_from_utf8())
		if not accept(event):
			retry(now)
			return

func counter(value: Variant) -> bool:
	return (value is float or value is int) and value >= 0 and value <= 9007199254740991 and int(value) == value

func accept(event: Variant) -> bool:
	if not event is Dictionary or event.get("version") != "0.1" or event.get("worldId") != WORLD or event.get("sessionId") != receipt.sessionId:
		return false
	var ordinal: Variant = event.get("seq")
	var payload: Variant = event.get("payload")
	var kind: Variant = event.get("type")
	if not counter(ordinal) or not payload is Dictionary or not kind is String:
		return false
	if sequence >= 0 and ordinal != sequence + 1:
		return false
	if not snapshot and kind != "transport.snapshot":
		return false
	sequence = int(ordinal)
	match kind:
		"transport.snapshot":
			if not counter(payload.get("epoch")) or not counter(payload.get("transportSeq")) or not payload.get("vehicles") is Array:
				return false
			transport_epoch = int(payload.epoch)
			transport_sequence = int(payload.transportSeq)
			snapshot = true
			vehicle = {}
			update_vehicle(payload.vehicles)
		"transport.delta":
			if (payload.get("epoch") != transport_epoch or payload.get("transportSeq") != transport_sequence + 1
					or not payload.get("upserts") is Array or not payload.get("removals") is Array):
				return false
			transport_sequence += 1
			if "demo-tram" in payload.removals:
				vehicle = {}
			update_vehicle(payload.upserts)
	return true

func update_vehicle(upserts: Array) -> void:
	for item in upserts:
		if item is Dictionary and item.get("id") == "demo-tram" and item.get("source") == "fixture":
			vehicle = item
