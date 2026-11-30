class_name CelestialBody
extends RefCounted
## One star, planet, dwarf planet, moon or black hole: what it is and how
## it moves.
## Units: masses in M☉, distances in AU, time in years.

enum Kind { STAR, PLANET, DWARF_PLANET, MOON, BLACK_HOLE }

var id: StringName = &""
var name_key: String = ""
## For bodies the player adds: the name is name_key with this number
## ("Star 2"); 0 for bodies named by name_key alone.
var name_number: int = 0
var kind: Kind = Kind.PLANET
## Index of the body it orbits in its StarSystem, or -1.
var parent: int = -1
var mass: float = 0.0
var radius: float = 0.0
## Stars: luminosity (L☉) and effective temperature (K).
var luminosity: float = 0.0
var temperature: float = 0.0
## Bond albedo: the share of starlight reflected back to space.
var albedo: float = 0.3
## Sidereal rotation period in hours; negative means retrograde.
var rotation_hours: float = 24.0
var axial_tilt_deg: float = 0.0
## North pole direction (J2000 equatorial), used for moons' and rings' planes.
var pole_ra_deg: float = 0.0
var pole_dec_deg: float = 90.0
## Name of the look in data/body_looks.json (presentation only).
var look: StringName = &""
## Rings: [{"inner": AU, "outer": AU, "color": palette id, "density": 0..1}].
var rings: Array[Dictionary] = []
## How it moves around its parent; null for a body that does not orbit.
var orbit: OrbitModel = null
## A moon or companion star massive enough that this body's orbit (or, for
## the first star, its place) is really the pair's centre of mass (Earth and
## the Moon, Pluto and Charon, Sirius A and B). -1 when none.
var barycenter_partner: int = -1
## True when the body circles its parent and the parent's partner together
## (a planet around two suns): its orbit is around their centre of mass.
var orbits_pair: bool = false
## True when the body's place along its orbit is approximate (no exact
## ephemeris was available for it).
var approximate_phase: bool = false
## Stars that age (StellarEvolution.fit): {"initial_mass" (M☉), "born"
## (years since J2000), "light", "size", "mass" (what its values are over
## the model's, while it is "remnant" or not, as when it was fitted), "look"
## (its own), "applied" (the moment its values are from)}; empty for bodies
## that do not age.
var evolution: Dictionary = {}


func is_star() -> bool:
	return kind == Kind.STAR


## A copy that can change without changing this one (orbit models are
## shared: they never change).
func copy() -> CelestialBody:
	var other: CelestialBody = CelestialBody.new()
	for property: Dictionary in get_property_list():
		if property["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var value: Variant = get(property["name"])
			other.set(property["name"], value.duplicate(true) if value is Array or value is Dictionary else value)
	return other


## What the body is, as plain data (its orbit left out), for system codes.
func to_data() -> Dictionary:
	var colors: Array[Dictionary] = []
	for ring: Dictionary in rings:
		colors.append({"inner": ring["inner"], "outer": ring["outer"], "color": str(ring["color"]), "density": ring["density"]})
	return {
		"id": str(id), "name_key": name_key, "name_number": name_number, "kind": kind, "parent": parent,
		"mass": mass, "radius": radius, "luminosity": luminosity, "temperature": temperature, "albedo": albedo,
		"rotation_hours": rotation_hours, "axial_tilt_deg": axial_tilt_deg, "pole_ra_deg": pole_ra_deg,
		"pole_dec_deg": pole_dec_deg, "look": str(look), "rings": colors, "evolution": evolution.duplicate(),
	}


## Sets what to_data gave (as JSON brings it back) on a body. False, and
## nothing guaranteed, when the data is not a body's: it may come from a
## pasted code.
static func apply_data(b: CelestialBody, data: Dictionary) -> bool:
	for key: String in ["mass", "radius", "luminosity", "temperature", "albedo", "rotation_hours", "axial_tilt_deg", "pole_ra_deg", "pole_dec_deg", "kind", "parent", "name_number"]:
		if not (data.get(key) is float or data.get(key) is int) or not is_finite(float(data[key])):
			return false
	for key: String in ["id", "name_key", "look"]:
		if not data.get(key) is String:
			return false
	if not data.get("rings") is Array or int(data["kind"]) < 0 or int(data["kind"]) >= Kind.size():
		return false
	if float(data["mass"]) < 0.0 or float(data["radius"]) <= 0.0:
		return false
	b.id = StringName(data["id"])
	b.name_key = data["name_key"]
	b.name_number = int(data["name_number"])
	b.kind = int(data["kind"]) as Kind
	b.parent = int(data["parent"])
	for key: String in ["mass", "radius", "luminosity", "temperature", "albedo", "rotation_hours", "axial_tilt_deg", "pole_ra_deg", "pole_dec_deg"]:
		b.set(key, float(data[key]))
	b.look = StringName(data["look"])
	b.rings.clear()
	for ring: Variant in data["rings"]:
		if not ring is Dictionary:
			return false
		var r: Dictionary = ring
		for key: String in ["inner", "outer", "density"]:
			if not r.get(key) is float or not is_finite(float(r[key])):
				return false
		b.rings.append({"inner": float(r["inner"]), "outer": float(r["outer"]), "color": StringName(str(r.get("color", "dust"))), "density": float(r["density"])})
	b.evolution = {}
	var evolution_data: Variant = data.get("evolution", {})
	if evolution_data is Dictionary and not (evolution_data as Dictionary).is_empty():
		var e: Dictionary = evolution_data
		for key: String in ["initial_mass", "born", "light", "size", "mass", "applied"]:
			if not (e.get(key) is float or e.get(key) is int) or not is_finite(float(e[key])):
				return false
		if float(e["initial_mass"]) <= 0.0 or float(e["light"]) <= 0.0 or float(e["size"]) <= 0.0 or float(e["mass"]) <= 0.0:
			return false
		b.evolution = {
			"initial_mass": float(e["initial_mass"]), "born": float(e["born"]), "light": float(e["light"]),
			"size": float(e["size"]), "mass": float(e["mass"]), "remnant": bool(e.get("remnant", false)),
			"look": str(e.get("look", data["look"])), "applied": float(e["applied"]),
		}
	return true
