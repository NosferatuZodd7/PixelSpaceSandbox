class_name StellarEvolution
extends RefCounted
## Simplified stellar evolution by mass (data/stellar_tracks.json): where a
## star of a given starting mass is in its life at a given age, its phase,
## light, size, temperature and mass. Sun-like stars brighten, swell into
## red giants, shed their envelopes and end as white dwarfs; stars from
## 8 M☉ swell into red supergiants and explode, leaving a neutron star or a
## black hole; red dwarfs live almost forever.
##
## Units: M☉, years, L☉, AU, K.

const PATH: String = "res://data/stellar_tracks.json"
const SUN_TEMPERATURE: float = 5772.0
## Phases a star can be in, in order of life.
const PHASES: Array[StringName] = [
	&"main_sequence", &"subgiant", &"red_giant", &"horizontal_branch", &"asymptotic_giant", &"red_supergiant",
	&"white_dwarf", &"neutron_star", &"black_hole",
]
const GIANT_PHASES: Array[StringName] = [&"subgiant", &"red_giant", &"asymptotic_giant", &"red_supergiant"]

static var _data: Dictionary = {}
## Tracks already worked out for a mass: mass -> [{"t", "phase", "L", "R", "M"}].
static var _tracks: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_data = parsed if parsed is Dictionary else {}
	return _data


## Years a star of this starting mass spends on the main sequence.
static func lifetime(mass: float) -> float:
	var rule: Dictionary = data()["lifetime_gyr"]
	return (float(rule["scale"]) * pow(mass, float(rule["power"])) + float(rule["floor"])) * 1e9


## Whether a star of this starting mass ends in a supernova.
static func explodes(mass: float) -> bool:
	return mass >= float(data()["high_mass"]["min_mass"])


## The age (years) at which a star of this starting mass dies: it becomes
## a white dwarf, or explodes.
static func death_age(mass: float) -> float:
	var track: Array = _track(mass)
	return float(track[track.size() - 1]["t"]) * lifetime(mass)


## The age (years) at which a star of this starting mass enters a phase
## (INF if it never does).
static func phase_start(mass: float, phase: StringName) -> float:
	for point: Dictionary in _track(mass):
		if point["phase"] == phase:
			return float(point["t"]) * lifetime(mass)
	if phase == remnant_phase(mass):
		return death_age(mass)
	return INF


## What is left when a star of this starting mass dies.
static func remnant_phase(mass: float) -> StringName:
	if not explodes(mass):
		return &"white_dwarf"
	if mass < float(data()["neutron_star"]["below_initial_mass"]):
		return &"neutron_star"
	return &"black_hole"


## Whether entering this phase is a sudden change (a helium flash, a
## planetary nebula, a supernova).
static func is_sudden(phase: StringName) -> bool:
	return (data()["sudden"] as Array).has(String(phase))


## A star of this starting mass at this age: {"phase": StringName,
## "luminosity" (L☉), "radius" (AU), "temperature" (K), "mass" (M☉)}.
static func at(mass: float, age: float) -> Dictionary:
	var life: float = lifetime(mass)
	var x: float = maxf(age, 0.0) / life
	var track: Array = _track(mass)
	var last: Dictionary = track[track.size() - 1]
	if x >= float(last["t"]):
		return _remnant(mass, float(last["M"]), age - float(last["t"]) * life)
	var k: int = 0
	while k + 1 < track.size() and float(track[k + 1]["t"]) <= x:
		k += 1
	var a: Dictionary = track[k]
	var b: Dictionary = track[mini(k + 1, track.size() - 1)]
	var span: float = float(b["t"]) - float(a["t"])
	var f: float = (x - float(a["t"])) / span if span > 0.0 else 0.0
	var luminosity: float = float(a["L"]) * pow(float(b["L"]) / float(a["L"]), f)
	var radius_sun: float = float(a["R"]) * pow(float(b["R"]) / float(a["R"]), f)
	return _star(a["phase"], luminosity, radius_sun, lerpf(float(a["M"]), float(b["M"]), f))


static func _star(phase: StringName, luminosity: float, radius_sun: float, mass: float) -> Dictionary:
	var temperature: float = SUN_TEMPERATURE * pow(luminosity / (radius_sun * radius_sun), 0.25) if luminosity > 0.0 else 0.0
	return {
		"phase": phase, "luminosity": luminosity, "radius": radius_sun * Units.SOLAR_RADIUS_KM / Units.AU_KM,
		"temperature": temperature, "mass": mass,
	}


## What is left, a time (years) after the star died with this mass.
static func _remnant(mass: float, last_mass: float, since: float) -> Dictionary:
	var phase: StringName = remnant_phase(mass)
	match phase:
		&"white_dwarf":
			var rule: Dictionary = data()["white_dwarf"]
			var left: float = minf(float(rule["mass"][0]) * mass + float(rule["mass"][1]), float(rule["max_mass"]))
			var radius_sun: float = float(rule["radius_rsun_at_0_6"]) * pow(left / 0.6, -1.0 / 3.0)
			var cooled: float = float(rule["luminosity_at_1_gyr"]) * pow(maxf(since, 1.0) / 1e9, float(rule["cooling_power"]))
			return _star(phase, minf(cooled, float(rule["max_luminosity"])), radius_sun, left)
		&"neutron_star":
			var rule: Dictionary = data()["neutron_star"]
			return _star(phase, float(rule["luminosity"]), float(rule["radius_km"]) / Units.SOLAR_RADIUS_KM, float(rule["mass"]))
	var rule: Dictionary = data()["black_hole"]
	var hole: float = maxf(float(rule["share_of_mass"]) * last_mass, float(rule["min_mass"]))
	# The horizon: 2GM/c².
	var horizon_au: float = 2.0 * Units.G * hole / (Units.C * Units.C)
	return {"phase": phase, "luminosity": 0.0, "radius": horizon_au, "temperature": 0.0, "mass": hole}


## Makes a star age from now on: it was born with initial_mass (its mass
## if 0) age years before time t, and keeps its own light, size and mass
## (what was measured) by scaling the model's, for as long as it stays alive
## or stays the remnant it is now.
static func fit(body: CelestialBody, age: float, t: float, initial_mass: float = 0.0) -> void:
	var start: float = initial_mass if initial_mass > 0.0 else body.mass
	var model: Dictionary = at(start, age)
	var remnant: bool = is_remnant(model["phase"])
	body.evolution = {
		"initial_mass": start, "born": t - age, "remnant": remnant, "look": String(body.look), "applied": t,
		"light": body.luminosity / model["luminosity"] if model["luminosity"] > 0.0 and body.luminosity > 0.0 else 1.0,
		"size": body.radius / model["radius"] if body.radius > 0.0 else 1.0,
		"mass": body.mass / model["mass"] if body.mass > 0.0 else 1.0,
	}


static func is_remnant(phase: StringName) -> bool:
	return phase == &"white_dwarf" or phase == &"neutron_star" or phase == &"black_hole"


## Where a fitted star (see fit) is at time t: at() for its age, scaled to
## it, plus "kind" (CelestialBody.Kind) and "look".
static func state_of(body: CelestialBody, t: float) -> Dictionary:
	var e: Dictionary = body.evolution
	var model: Dictionary = at(float(e["initial_mass"]), t - float(e["born"]))
	var phase: StringName = model["phase"]
	var luminosity: float = model["luminosity"]
	var radius: float = model["radius"]
	var mass: float = model["mass"]
	if is_remnant(phase) == bool(e["remnant"]):
		luminosity *= float(e["light"])
		radius *= float(e["size"])
		mass *= float(e["mass"])
	var radius_sun: float = radius * Units.AU_KM / Units.SOLAR_RADIUS_KM
	var temperature: float = SUN_TEMPERATURE * pow(luminosity / (radius_sun * radius_sun), 0.25) if luminosity > 0.0 else 0.0
	var looks: Dictionary = data()["looks"]
	var look: StringName = StringName(e.get("look", String(body.look)))
	if looks.has(String(phase)):
		look = StringName(looks[String(phase)])
	elif temperature < float(looks["red_below_k"]):
		look = StringName(looks["red"])
	elif temperature > float(looks["blue_above_k"]):
		look = StringName(looks["blue"])
	return {
		"phase": phase, "luminosity": luminosity, "radius": radius, "temperature": temperature, "mass": mass, "look": look,
		"kind": CelestialBody.Kind.BLACK_HOLE if phase == &"black_hole" else CelestialBody.Kind.STAR,
	}


## The Sun-scaled track points turned into this mass's: t (share of the
## lifetime), phase, L (L☉), R (R☉), M (M☉).
static func _track(mass: float) -> Array:
	if _tracks.has(mass):
		return _tracks[mass]
	var family: Dictionary = data()["high_mass"] if explodes(mass) else data()["low_mass"]
	var ms_l: float = _piecewise(data()["main_sequence_luminosity"], mass)
	var ms_r: float = _piecewise(data()["main_sequence_radius"], mass)
	var giant: Dictionary = data()["giant_power"]
	var supergiant: Dictionary = data()["supergiant_power"]
	var track: Array = []
	for point: Dictionary in family["points"]:
		var l_scale: float = ms_l
		var r_scale: float = ms_r
		match str(point["scale"]):
			"giant":
				l_scale = pow(ms_l, float(giant["L"]))
				r_scale = pow(ms_l, float(giant["R"]))
			"supergiant":
				l_scale = pow(mass / 15.0, float(supergiant["L"]))
				r_scale = pow(mass / 15.0, float(supergiant["R"]))
		var made: Dictionary = {
			"t": float(point["t"]), "phase": StringName(point["phase"]),
			"L": float(point["L"]) * l_scale, "R": float(point["R"]) * r_scale, "M": float(point["M"]) * mass,
		}
		if not track.is_empty():
			var before: Dictionary = track[track.size() - 1]
			if made["t"] > before["t"] and GIANT_PHASES.has(made["phase"]):
				made["L"] = maxf(made["L"], before["L"])
				made["R"] = maxf(made["R"], before["R"])
		track.append(made)
	_tracks[mass] = track
	return track


## A law in pieces: [[up to mass, factor, power], …] (factor × mass^power).
static func _piecewise(pieces: Array, mass: float) -> float:
	for piece: Array in pieces:
		if mass <= float(piece[0]):
			return float(piece[1]) * pow(mass, float(piece[2]))
	var top: Array = pieces[pieces.size() - 1]
	return float(top[1]) * pow(mass, float(top[2]))
