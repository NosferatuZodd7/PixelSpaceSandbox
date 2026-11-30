class_name NewSystem
extends RefCounted
## Where a new game's system comes from, as a spec the new system dialog
## (and later a system code) gives: {"preset": id} for a real system from
## data/presets, {"scenario": id} for a "what if?" story on one, {"random":
## settings} for one SystemGenerator makes, {"code": text} for a system
## code (SystemCode). Only systems in the catalogue (data/new_system.json)
## can be asked for: a spec may come from a pasted code.

const CATALOGUE_PATH: String = "res://data/new_system.json"
const PRESET_PATH: String = "res://data/presets/%s.json"


static func catalogue() -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOGUE_PATH))
	return data if data is Dictionary else {}


## The real systems offered, in order.
static func preset_ids() -> PackedStringArray:
	return PackedStringArray(catalogue().get("presets", []))


## The most of each thing a system may have (see data/new_system.json).
static func limits() -> Dictionary:
	return catalogue().get("limits", {})


## The "what if?" scenarios offered, in order.
static func scenario_ids() -> PackedStringArray:
	var ids: PackedStringArray = []
	for scenario: Dictionary in scenarios():
		ids.append(str(scenario.get("id", "")))
	return ids


static func scenarios() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for entry: Variant in catalogue().get("scenarios", []):
		if entry is Dictionary:
			list.append(entry)
	return list


## {"system": StarSystem, "errors": PackedStringArray, "changes": the
## changes to make once the simulation runs (apply_changes), "speed": the
## time speed preset to start at, or "", "spec": the spec without a code,
## and for a code "start" (years) and "replay" (SystemCode.replay)}.
static func build(spec: Dictionary) -> Dictionary:
	if spec.has("code"):
		var decoded: Dictionary = SystemCode.decode(str(spec["code"]))
		if decoded.has("error"):
			var refused: PackedStringArray = [String(TranslationServer.translate(decoded["error"]))]
			return {"system": StarSystem.new(), "errors": refused, "changes": [], "speed": "", "spec": spec}
		var from_code: Dictionary = build(decoded["spec"])
		from_code["start"] = decoded["start"]
		from_code["replay"] = decoded["changes"]
		return from_code
	if spec.get("random") is Dictionary:
		var made: Dictionary = SystemGenerator.generate(spec["random"], limits())
		var generated: Dictionary = PresetLoader.parse(made["preset"])
		generated["changes"] = []
		generated["speed"] = ""
		generated["spec"] = spec
		return generated
	var preset: String = str(spec.get("preset", ""))
	var changes: Array = []
	var speed: String = ""
	var view_au: float = NAN
	if spec.has("scenario"):
		var found: Dictionary = {}
		for scenario: Dictionary in scenarios():
			if scenario.get("id") == spec["scenario"]:
				found = scenario
		preset = str(found.get("preset", ""))
		changes = found.get("changes", [])
		speed = str(found.get("speed", ""))
		view_au = float(found.get("view_au", NAN))
	if not preset_ids().has(preset):
		var errors: PackedStringArray = ["no such system: %s" % JSON.stringify(spec)]
		return {"system": StarSystem.new(), "errors": errors, "changes": [], "speed": "", "spec": spec}
	var built: Dictionary = PresetLoader.load_file(PRESET_PATH % preset)
	built["spec"] = spec
	if not is_nan(view_au):
		(built["system"] as StarSystem).view_au = view_au
	built["changes"] = changes
	built["speed"] = speed
	return built


## Makes a scenario's changes (see data/new_system.json) to a simulation
## that has just started. Returns what could not be done.
static func apply_changes(simulation: Simulation, changes: Array) -> PackedStringArray:
	var errors: PackedStringArray = []
	var powers: Array[Dictionary] = PowerCatalog.load_file()["powers"]
	for entry: Variant in changes:
		var change: Dictionary = entry if entry is Dictionary else {}
		if change.has("place"):
			_place(simulation, change, powers, errors)
		elif change.has("remove") or change.has("become"):
			var id: String = str(change.get("remove", change.get("become")))
			var index: int = simulation.system.index_of(StringName(id))
			if index == -1:
				errors.append("no body '%s'" % id)
			elif change.has("remove"):
				simulation.remove_body(index, "FRONT_REMOVED")
			else:
				simulation.transform_body(index, _become(simulation.system.body(index), change.get("into", {})), "FRONT_CHANGED")
		else:
			errors.append("unknown change %s" % JSON.stringify(entry))
	return errors


static func _place(simulation: Simulation, change: Dictionary, powers: Array[Dictionary], errors: PackedStringArray) -> void:
	var power: Dictionary = {}
	for candidate: Dictionary in powers:
		if candidate["id"] == change["place"] and candidate.has("body"):
			power = candidate
	var at: Array = change.get("at_au", [])
	if power.is_empty() or at.size() != 2:
		errors.append("cannot place %s" % JSON.stringify(change))
		return
	var body: CelestialBody = PowerCatalog.make_body(power, simulation.system, simulation.clock.time)
	var point: PackedFloat64Array = simulation.point_in_plane(float(at[0]), float(at[1]))
	var v: PackedFloat64Array
	if change.has("towards_au"):
		var towards: Array = change["towards_au"]
		var direction: Vector2 = (Vector2(float(towards[0]), float(towards[1])) - Vector2(point[0], point[1])).normalized()
		var speed: float = Units.au_from_km(float(change.get("kms", 20.0))) * Units.YEAR_SECONDS
		var state: NBodyState = simulation.state
		v = PackedFloat64Array([state.view_vel[0] + direction.x * speed, state.view_vel[1] + direction.y * speed, state.view_vel[2]])
	else:
		v = simulation.circular_velocity(point[0], point[1], point[2], body.mass)
	simulation.place_body(body, point[0], point[1], point[2], v[0], v[1], v[2], "FRONT_PLACED")


## A copy of a body turned into what the fields say (as a power's body).
static func _become(body: CelestialBody, fields: Dictionary) -> CelestialBody:
	var into: CelestialBody = body.copy()
	if fields.has("kind"):
		into.kind = PresetLoader.KINDS[str(fields["kind"])]
	if fields.has("mass_suns"):
		into.mass = float(fields["mass_suns"])
	if fields.has("radius_km"):
		into.radius = Units.au_from_km(float(fields["radius_km"]))
	into.luminosity = float(fields.get("luminosity_lsun", into.luminosity))
	into.temperature = float(fields.get("temperature_k", into.temperature))
	into.look = StringName(str(fields.get("look", into.look)))
	return into
