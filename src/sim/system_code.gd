class_name SystemCode
extends RefCounted
## A system code: a short text that makes a system again, from where it
## started (a NewSystem spec and the starting moment) through the player's
## changes, each at the moment it was made (Simulation.change_log). Copied
## and pasted to share it; no servers.
##
## The text is "PSS1-" and base64 of: the JSON's size and a checksum (four
## bytes each), then the JSON deflated. A pasted code is checked before it
## is unpacked, and every change before it is made: it may be anything.

const PREFIX: String = "PSS1-"
## The biggest unpacked code accepted (bytes).
const MAX_SIZE: int = 1 << 22
const OPS: PackedStringArray = ["place", "remove", "fling", "become", "pulse", "light", "collisions", "gravity", "ageing"]


static func encode(spec: Dictionary, start: float, changes: Array[Dictionary]) -> String:
	var raw: PackedByteArray = JSON.stringify({"spec": spec, "start": start, "changes": changes}, "", false, true).to_utf8_buffer()
	var packed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_DEFLATE)
	var head: PackedByteArray = PackedByteArray()
	head.resize(8)
	head.encode_u32(0, raw.size())
	head.encode_u32(4, hash(packed))
	return PREFIX + Marshalls.raw_to_base64(head + packed)


## {"spec", "start", "changes"} from a code, or {"error": a translation
## key} when it is not one.
static func decode(text: String) -> Dictionary:
	var body: String = text.strip_edges().replace(" ", "").replace("\n", "").replace("\r", "").replace("\t", "")
	if not body.begins_with(PREFIX):
		return {"error": "CODE_ERROR_NOT_A_CODE"}
	body = body.substr(PREFIX.length())
	var base64: RegEx = RegEx.create_from_string("^[A-Za-z0-9+/]+={0,2}$")
	if body.length() % 4 != 0 or base64.search(body) == null:
		return {"error": "CODE_ERROR_BROKEN"}
	var bytes: PackedByteArray = Marshalls.base64_to_raw(body)
	if bytes.size() < 9:
		return {"error": "CODE_ERROR_BROKEN"}
	var size: int = bytes.decode_u32(0)
	var packed: PackedByteArray = bytes.slice(8)
	if size <= 0 or size > MAX_SIZE or bytes.decode_u32(4) != hash(packed):
		return {"error": "CODE_ERROR_BROKEN"}
	var raw: PackedByteArray = packed.decompress(size, FileAccess.COMPRESSION_DEFLATE)
	var json: JSON = JSON.new()
	if raw.size() != size or json.parse(raw.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {"error": "CODE_ERROR_BROKEN"}
	var data: Dictionary = json.data
	if not data.get("spec") is Dictionary or (data["spec"] as Dictionary).has("code") \
			or not _finite([data.get("start")]) or not data.get("changes") is Array:
		return {"error": "CODE_ERROR_BROKEN"}
	return {"spec": data["spec"], "start": float(data["start"]), "changes": data["changes"]}


## Makes a code's changes again, in order, each at its moment. Returns "" or
## the translation key of what was wrong (what came before stays made).
static func replay(simulation: Simulation, changes: Array) -> String:
	for entry: Variant in changes:
		var change: Dictionary = entry if entry is Dictionary else {}
		if not OPS.has(change.get("op")) or not _finite([change.get("t"), change.get("rails_tau", 0.0)]):
			return "CODE_ERROR_BROKEN"
		var t: float = float(change["t"])
		var tau: float = float(change.get("rails_tau", 0.0))
		if t < simulation.clock.time or tau < 0.0:
			return "CODE_ERROR_BROKEN"
		# The kernel's rails followed the time speed of the moment.
		simulation.state.rails_tau = tau
		simulation.set_time(t)
		if not _make(simulation, change):
			return "CODE_ERROR_BROKEN"
	return ""


static func _make(simulation: Simulation, change: Dictionary) -> bool:
	var count: int = simulation.system.size()
	var index: int = int(change["index"]) if _finite([change.get("index")]) else -1
	var label: String = str(change.get("label", "FRONT_PLACED"))
	match str(change["op"]):
		"place":
			var at: Array = change.get("at", []) if change.get("at") is Array else []
			var body: CelestialBody = CelestialBody.new()
			if at.size() != 6 or not _finite(at) or not change.get("body") is Dictionary or not CelestialBody.apply_data(body, change["body"]):
				return false
			if body.parent >= count or simulation.system.index_of(body.id) != -1:
				return false
			simulation.place_body(body, float(at[0]), float(at[1]), float(at[2]), float(at[3]), float(at[4]), float(at[5]), label)
		"remove":
			if index < 0 or index >= count:
				return false
			simulation.remove_body(index, label)
		"fling":
			var v: Array = change.get("v", []) if change.get("v") is Array else []
			if index < 0 or index >= count or v.size() != 3 or not _finite(v):
				return false
			simulation.fling(index, float(v[0]), float(v[1]), float(v[2]), label)
		"become":
			if index < 0 or index >= count or not change.get("body") is Dictionary:
				return false
			var into: CelestialBody = simulation.system.body(index).copy()
			if not CelestialBody.apply_data(into, change["body"]) or into.parent >= count:
				return false
			simulation.transform_body(index, into, label)
		"pulse":
			if index < 0 or index >= count:
				return false
			simulation.light_pulse(index)
		"light":
			if not _finite([change.get("factor")]) or float(change["factor"]) <= 0.0:
				return false
			simulation.set_light_slowdown(INF if bool(change.get("instant", false)) else float(change["factor"]))
		"collisions":
			simulation.set_collisions(bool(change.get("on", true)))
		"ageing":
			simulation.set_ageing(bool(change.get("on", true)))
		"gravity":
			if not _finite([change.get("scale")]) or float(change["scale"]) <= 0.0:
				return false
			simulation.set_gravity_scale(float(change["scale"]))
	return true


static func _finite(values: Array) -> bool:
	for value: Variant in values:
		if not (value is float or value is int) or not is_finite(float(value)):
			return false
	return true
