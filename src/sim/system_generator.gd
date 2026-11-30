class_name SystemGenerator
extends RefCounted
## Makes a random but plausible star system from a seed and the player's
## requirements, as preset data (the format of data/presets) that
## PresetLoader reads. The same seed and settings always give the same
## system.
##
## Settings (a missing key or -1 means "at random"): seed; stars (1–4);
## planets; moons; inner_belt, kuiper_belt, oort_cloud (0 no, 1 yes);
## comets; habitable (true: at least one planet in the habitable zone).
##
## Plausible: star types weighted like real ones; two or more stars in
## stable hierarchical pairs; rocky planets inside the snow line and giants
## outside; neighbouring planets at least ten mutual Hill radii apart; moons
## between three planet radii and a third of the Hill sphere. Requests are
## held to the limits in data/new_system.json and anything that could not be
## made is said in "warnings", never left out silently.

## Spectral classes: [share of stars, lightest and heaviest mass (M☉), look].
const CLASSES: Array[Array] = [
	[0.70, 0.08, 0.45, &"star_red"], [0.15, 0.45, 0.8, &"sun"], [0.08, 0.8, 1.04, &"sun"],
	[0.04, 1.04, 1.4, &"sun"], [0.02, 1.4, 2.1, &"star_white"], [0.01, 2.1, 8.0, &"star_blue"],
]
## How many stars a system has: shares for 1, 2, 3 and 4.
const MULTIPLICITY: Array[float] = [0.55, 0.33, 0.09, 0.03]
## Neighbouring planets at least this many mutual Hill radii apart.
const HILL_SPACING: float = 10.0
const LETTERS: String = "bcdefghijklmnopqrstuvwxyz"
## Particles in each kind of belt.
const BELT_COUNTS: Dictionary[String, int] = {"inner_belt": 800, "kuiper_belt": 600, "oort_cloud": 500}

## Planets weigh at most this share of what they circle (Jupiter is a
## thousandth of the Sun): giants around the smallest stars are smaller.
const MAX_PLANET_SHARE: float = 0.003

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## The heaviest planet allowed here (Earths).
var _max_planet: float = INF
var _limits: Dictionary = {}
var _warnings: PackedStringArray = []


## {"preset": preset data, "warnings": PackedStringArray, "cost": the load
## against the limits, 0 to 1}.
static func generate(settings: Dictionary, limits: Dictionary) -> Dictionary:
	var generator: SystemGenerator = SystemGenerator.new()
	return generator._generate(settings, limits)


## The load a system puts on the simulation, 0 to 1 within the limits: its
## bodies (whose work grows as their square) and its small bodies.
static func cost(bodies: int, particles: int, limits: Dictionary) -> float:
	var body_share: float = float(bodies) / float(limits.get("bodies", 64))
	return 0.7 * body_share * body_share + 0.3 * float(particles) / float(limits.get("particles", 4000))


func _generate(settings: Dictionary, limits: Dictionary) -> Dictionary:
	_limits = limits
	var seed_value: int = int(settings.get("seed", 1))
	_rng.seed = hash(seed_value)
	var name: String = "PSS %04d" % (absi(seed_value) % 10000)
	var bodies: Array[Dictionary] = []

	# Stars: the heaviest first, then its companions in pairs.
	var star_count: int = _setting(settings, "stars", _pick(MULTIPLICITY) + 1, 1, int(limits.get("stars", 4)))
	var primary_mass: float = _star_mass()
	var masses: Array[float] = [primary_mass]
	for k: int in star_count - 1:
		masses.append(maxf(0.08, primary_mass * _rng.randf_range(0.1, 1.0)))
	for k: int in star_count:
		bodies.append(_star(name, k, masses[k]))
	var zone: Vector2 = _arrange_stars(bodies, masses)
	# Planets circle the first star, or both of a close pair.
	var around_pair: bool = _close_pair(bodies)
	var central: float = masses[0] + (masses[1] if around_pair else 0.0)
	var luminosity: float = float(bodies[0]["luminosity_lsun"]) + (float(bodies[1]["luminosity_lsun"]) if around_pair else 0.0)

	# Planets, from an anchor outwards (and inwards when the habitable zone
	# is the anchor).
	_max_planet = MAX_PLANET_SHARE * central * Units.SOLAR_MASS_KG / Units.EARTH_MASS_KG
	var snow_line: float = 2.7 * sqrt(luminosity)
	var hz: Vector2 = Vector2(Astro.habitable_zone_inner(luminosity), Astro.habitable_zone_outer(luminosity))
	var wanted: int = _setting(settings, "planets", _rng.randi_range(1, 8), 0, int(limits.get("planets", 12)))
	var habitable: bool = bool(settings.get("habitable", false))
	var orbits: Array[Vector2] = []  # (a, mass in Earths), inside out
	if wanted > 0:
		var anchor: float = zone.x * exp(_rng.randf_range(0.2, 1.0))
		if habitable:
			anchor = sqrt(hz.x * hz.y)
			if anchor < zone.x or anchor > zone.y:
				_warnings.append("NEW_WARN_NO_HABITABLE")
				anchor = zone.x * exp(_rng.randf_range(0.2, 1.0))
				habitable = false
		orbits.append(Vector2(anchor, _rng.randf_range(0.5, 3.0) if habitable else _planet_mass(anchor, snow_line)))
		var out_open: bool = true
		var in_open: bool = habitable
		var outward: bool = true
		while orbits.size() < wanted and (out_open or in_open):
			outward = (outward and out_open) or not in_open
			var edge: Vector2 = orbits[orbits.size() - 1] if outward else orbits[0]
			var a: float = edge.x * (_rng.randf_range(1.35, 2.2) if outward else 1.0 / _rng.randf_range(1.35, 2.2))
			var mass: float = _planet_mass(a, snow_line)
			# At least HILL_SPACING mutual Hill radii from the neighbour.
			var x: float = pow((edge.y + mass) * Units.EARTH_MASS_KG / Units.SOLAR_MASS_KG / (3.0 * central), 1.0 / 3.0)
			var spacing: float = (1.0 + HILL_SPACING * x * 0.5) / maxf(1.0 - HILL_SPACING * x * 0.5, 0.05)
			a = maxf(a, edge.x * spacing) if outward else minf(a, edge.x / spacing)
			if outward and a > zone.y:
				out_open = false
				continue
			if not outward and a < zone.x:
				in_open = false
				continue
			if outward:
				orbits.append(Vector2(a, mass))
			else:
				orbits.push_front(Vector2(a, mass))
			outward = not outward
		if orbits.size() < wanted:
			_warnings.append("NEW_WARN_FEWER_PLANETS")
	var host: String = bodies[0]["id"]
	for k: int in orbits.size():
		bodies.append(_planet(name, k, host, orbits[k], hz, central if around_pair else 0.0))

	# Moons, most around the heaviest planets.
	var planets: Array[Dictionary] = bodies.filter(func(b: Dictionary) -> bool: return b["kind"] == "planet")
	var moons_wanted: int = _setting(settings, "moons", _rng.randi_range(0, planets.size() * 2), 0, int(limits.get("moons", 30)))
	var room: int = int(limits.get("bodies", 64)) - bodies.size()
	if moons_wanted > room:
		_warnings.append("NEW_WARN_BODY_LIMIT")
		moons_wanted = room
	var moons_of: Dictionary[String, int] = {}
	for m: int in moons_wanted:
		if planets.is_empty():
			_warnings.append("NEW_WARN_NO_MOONS")
			break
		var weights: Array[float] = []
		for planet: Dictionary in planets:
			weights.append(sqrt(float(planet["mass_kg"])))
		var chosen: Dictionary = planets[_pick(weights)]
		moons_of[chosen["id"]] = moons_of.get(chosen["id"], 0) + 1
	for planet: Dictionary in planets:
		bodies.append_array(_moons(planet, moons_of.get(planet["id"], 0), central))

	# Belts, the Oort cloud and comets.
	var belts: Array[Dictionary] = []
	var last: float = orbits[orbits.size() - 1].x if not orbits.is_empty() else zone.x
	var inner: Vector2 = Vector2(0.6 * snow_line, 0.95 * snow_line)
	for planet: Vector2 in orbits:
		if planet.x > inner.x * 0.8 and planet.x < inner.y * 1.25:
			inner = Vector2.ZERO
	var places: Dictionary[String, Vector2] = {
		"inner_belt": inner,
		"kuiper_belt": Vector2(maxf(last * 1.4, snow_line * 8.0), maxf(last * 2.0, snow_line * 11.0)),
		"oort_cloud": Vector2(2000.0, 100000.0) * sqrt(central),
	}
	var particles: int = 0
	for kind: String in ["inner_belt", "kuiper_belt", "oort_cloud"]:
		var want: int = int(settings.get(kind, -1))
		if want == -1:
			want = 1 if _rng.randf() < 0.5 else 0
		if want == 0:
			continue
		var place: Vector2 = places[kind]
		var count: int = BELT_COUNTS[kind]
		if place.x <= 0.0 or (around_pair and kind != "oort_cloud" and place.x < 3.5 * zone.x):
			_warnings.append("NEW_WARN_NO_BELT")
			continue
		if particles + count > int(limits.get("particles", 4000)):
			_warnings.append("NEW_WARN_PARTICLE_LIMIT")
			continue
		particles += count
		belts.append(_belt(kind, seed_value, host, place, count))
	var comets: Array[Dictionary] = []
	var comet_count: int = _setting(settings, "comets", _rng.randi_range(0, 3), 0, int(limits.get("comets", 10)))
	for k: int in comet_count:
		comets.append(_comet(name, k, host, luminosity))
	particles += comet_count

	var preset: Dictionary = {
		"id": "random_%d" % seed_value, "name_key": name, "about_key": "",
		"view_au": clampf(last * 1.2, 0.05, 80.0), "bodies": bodies, "belts": belts, "comets": comets,
	}
	return {"preset": preset, "warnings": _warnings, "cost": cost(bodies.size(), particles, limits)}


## A setting from 0 up to a limit, or at random; more than the limit is
## brought down to it, and said.
func _setting(settings: Dictionary, key: String, random_value: int, low: int, high: int) -> int:
	var value: int = int(settings.get(key, -1))
	if value < 0:
		return clampi(random_value, low, high)
	if value > high:
		_warnings.append("NEW_WARN_LIMIT")
	return clampi(value, low, high)


## An index drawn with these weights.
func _pick(weights: Array) -> int:
	var total: float = 0.0
	for w: float in weights:
		total += w
	var draw: float = _rng.randf() * total
	for k: int in weights.size():
		draw -= float(weights[k])
		if draw <= 0.0:
			return k
	return weights.size() - 1


func _star_mass() -> float:
	var shares: Array[float] = []
	for entry: Array in CLASSES:
		shares.append(entry[0])
	var c: Array = CLASSES[_pick(shares)]
	return exp(_rng.randf_range(log(float(c[1])), log(float(c[2]))))


## A main-sequence star of a mass: radius, light and temperature from the
## mass–radius and mass–luminosity relations.
func _star(name: String, k: int, mass: float) -> Dictionary:
	var radius: float = pow(mass, 0.8) if mass < 1.0 else pow(mass, 0.57)
	var light: float = 0.23 * pow(mass, 2.3)
	if mass >= 0.43:
		light = pow(mass, 4.0) if mass < 2.0 else 1.4 * pow(mass, 3.5)
	var temperature: float = 5772.0 * pow(light / (radius * radius), 0.25)
	var look: StringName = &"star_red"
	for entry: Array in CLASSES:
		if mass >= float(entry[1]):
			look = entry[3]
	return {
		"id": "star_%s" % "abcd"[k], "name_key": "%s %s" % [name, "ABCD"[k]], "kind": "star",
		"mass_kg": mass * Units.SOLAR_MASS_KG, "radius_km": radius * Units.SOLAR_RADIUS_KM,
		"luminosity_lsun": light, "temperature_k": roundf(temperature),
		"rotation_hours": _rng.randf_range(10.0, 40.0) * 24.0, "look": look,
		# Partway through its life (from its name, so the dice stay as they were).
		"age_gyr": minf(12.0, (0.1 + 0.8 * (hash([name, k]) % 1000) / 1000.0) * StellarEvolution.lifetime(mass) / 1e9),
	}


## Puts the companions on stable orbits in pairs: the second star close to
## the first (planets then circle both) or far from it, a third far from
## the pair, a fourth paired with the third. Returns where planets can be
## (AU, around the first star or the close pair).
func _arrange_stars(stars: Array[Dictionary], masses: Array[float]) -> Vector2:
	var reach: float = 40.0 * sqrt(masses[0])
	var near: float = maxf(0.02, 10.0 * float(stars[0]["radius_km"]) / Units.AU_KM)
	if stars.size() == 1:
		return Vector2(near, reach)
	var close: bool = stars.size() > 2 or _rng.randf() < 0.4
	var a: float = _rng.randf_range(0.05, 0.3) if close else _rng.randf_range(80.0, 400.0)
	var e: float = _rng.randf_range(0.0, 0.3)
	stars[0]["barycenter_partner"] = stars[1]["id"]
	stars[1]["parent"] = stars[0]["id"]
	stars[1]["orbit"] = _orbit(a, e, masses[0] + masses[1])
	if close:
		near = maxf(near, 3.5 * a * (1.0 + e))
	else:
		reach = minf(reach, 0.2 * a * (1.0 - e))
	if stars.size() >= 3:
		var far: float = _rng.randf_range(maxf(100.0, 10.0 * reach), maxf(500.0, 20.0 * reach))
		var far_e: float = _rng.randf_range(0.0, 0.3)
		var total: float = 0.0
		for mass: float in masses:
			total += mass
		stars[2]["parent"] = stars[0]["id"]
		stars[2]["orbit"] = _orbit(far, far_e, total)
		stars[2]["orbit"]["around_pair"] = true
		reach = minf(reach, 0.2 * far * (1.0 - far_e))
		if stars.size() == 4:
			stars[2]["barycenter_partner"] = stars[3]["id"]
			stars[3]["parent"] = stars[2]["id"]
			stars[3]["orbit"] = _orbit(_rng.randf_range(0.05, 0.3), _rng.randf_range(0.0, 0.3), masses[2] + masses[3])
	return Vector2(near, maxf(reach, near * 2.0))


static func _close_pair(stars: Array[Dictionary]) -> bool:
	return stars.size() > 1 and stars[1].has("orbit") and float(stars[1]["orbit"]["a_au"]) < 1.0


func _orbit(a: float, e: float, total_mass: float) -> Dictionary:
	return {
		"model": "elements", "a_au": a, "e": e, "i_deg": _rng.randf_range(0.0, 2.0), "node_deg": _rng.randf_range(0.0, 360.0),
		"arg_peri_deg": _rng.randf_range(0.0, 360.0), "mean_anomaly_deg": _rng.randf_range(0.0, 360.0),
		"period_days": Kepler.period_years(a, total_mass) * Units.YEAR_DAYS,
	}


## A planet's mass (Earths) at a distance: rocky inside the snow line, giants
## (or sometimes ice giants) outside.
func _planet_mass(a: float, snow_line: float) -> float:
	var mass: float = exp(_rng.randf_range(log(30.0), log(2000.0)))
	if a < snow_line:
		mass = exp(_rng.randf_range(log(0.05), log(8.0)))
	elif _rng.randf() < 0.35:
		mass = exp(_rng.randf_range(log(8.0), log(40.0)))
	return minf(mass, _max_planet)


## A planet at a distance with a mass (Earths). pair_mass: the mass of the
## close pair it circles (M☉), 0 when it circles one star.
func _planet(name: String, k: int, host: String, orbit: Vector2, hz: Vector2, pair_mass: float) -> Dictionary:
	var mass: float = orbit.y
	var a: float = orbit.x
	var radius: float = pow(mass, 0.28) if mass < 2.0 else minf(0.8 * pow(mass, 0.59), 11.2)
	var look: StringName = &"placed_gas"
	if mass < 8.0:
		look = [&"venus", &"rocky_dark"][_rng.randi() % 2] if a < hz.x else (&"placed_rocky" if a <= hz.y else [&"mars", &"icy"][_rng.randi() % 2])
	elif mass < 40.0:
		look = [&"neptune", &"uranus"][_rng.randi() % 2]
	else:
		look = [&"jupiter", &"saturn", &"placed_gas"][_rng.randi() % 3]
	var fields: Dictionary = {
		"id": "planet_%s" % LETTERS[k], "name_key": "%s %s" % [name, LETTERS[k]], "kind": "planet",
		"parent": host, "mass_kg": mass * Units.EARTH_MASS_KG, "radius_km": radius * Units.EARTH_RADIUS_KM,
		"rotation_hours": _rng.randf_range(9.0, 17.0) if mass > 8.0 else _rng.randf_range(10.0, 40.0),
		"look": look, "orbit": {},
	}
	var orbit_fields: Dictionary = {
		"model": "elements", "a_au": a, "e": absf(_rng.randfn(0.0, 0.03)), "i_deg": _rng.randf_range(0.0, 2.0),
		"node_deg": _rng.randf_range(0.0, 360.0), "arg_peri_deg": _rng.randf_range(0.0, 360.0),
		"mean_anomaly_deg": _rng.randf_range(0.0, 360.0),
	}
	if pair_mass > 0.0:
		orbit_fields["around_pair"] = true
		orbit_fields["period_days"] = Kepler.period_years(a, pair_mass + mass * Units.EARTH_MASS_KG / Units.SOLAR_MASS_KG) * Units.YEAR_DAYS
	fields["orbit"] = orbit_fields
	if mass > 40.0 and _rng.randf() < 0.3:
		var r: float = radius * Units.EARTH_RADIUS_KM
		fields["rings"] = [
			{"inner_km": 1.24 * r, "outer_km": 1.53 * r, "color": "dust", "density": 0.3},
			{"inner_km": 1.53 * r, "outer_km": 1.95 * r, "color": "sand", "density": 0.85},
			{"inner_km": 2.03 * r, "outer_km": 2.27 * r, "color": "desert", "density": 0.6},
		]
	return fields


## A planet's moons, spaced out between three planet radii and a third of
## its Hill sphere; fewer when they do not fit.
func _moons(planet: Dictionary, count: int, star_mass: float) -> Array[Dictionary]:
	var moons: Array[Dictionary] = []
	if count == 0:
		return moons
	var planet_mass: float = float(planet["mass_kg"]) / Units.SOLAR_MASS_KG
	var radius_au: float = float(planet["radius_km"]) / Units.AU_KM
	var hill: float = float(planet["orbit"]["a_au"]) * pow(planet_mass / (3.0 * star_mass), 1.0 / 3.0)
	var a: float = 3.0 * radius_au * _rng.randf_range(1.0, 2.0)
	for k: int in count:
		if a > hill / 3.0:
			_warnings.append("NEW_WARN_FEWER_MOONS")
			break
		var mass_kg: float = float(planet["mass_kg"]) * exp(_rng.randf_range(log(1e-6), log(1e-3 if planet_mass > 1e-4 else 1.2e-2)))
		var mass_earths: float = mass_kg / Units.EARTH_MASS_KG
		moons.append({
			"id": "%s_moon_%d" % [planet["id"], k + 1], "name_key": "%s %s" % [planet["name_key"], ["I", "II", "III", "IV", "V", "VI", "VII", "VIII"][k % 8]],
			"kind": "moon", "parent": planet["id"], "mass_kg": mass_kg, "radius_km": pow(mass_earths, 0.28) * Units.EARTH_RADIUS_KM,
			"look": [&"moon", &"icy", &"io", &"europa", &"callisto"][_rng.randi() % 5],
			"orbit": {
				"model": "elements", "a_au": a, "e": absf(_rng.randfn(0.0, 0.02)), "i_deg": _rng.randf_range(0.0, 3.0),
				"node_deg": _rng.randf_range(0.0, 360.0), "arg_peri_deg": _rng.randf_range(0.0, 360.0),
				"mean_anomaly_deg": _rng.randf_range(0.0, 360.0),
			},
		})
		a *= _rng.randf_range(1.5, 2.2)
	return moons


func _belt(kind: String, seed_value: int, host: String, place: Vector2, count: int) -> Dictionary:
	var belt: Dictionary = {
		"id": "%s_%d" % [kind, absi(seed_value)], "kind": {"inner_belt": "asteroid", "kuiper_belt": "icy", "oort_cloud": "oort"}[kind],
		"parent": host, "count": count, "a_au": [place.x, place.y], "e": [0.0, 0.2], "i_sigma_deg": 7.0,
		"radius_km": {"inner_belt": 20.0, "kuiper_belt": 50.0, "oort_cloud": 5.0}[kind],
	}
	if kind == "oort_cloud":
		belt["log_a"] = true
		belt["isotropic"] = true
		belt["e"] = [0.0, 0.6]
	return belt


func _comet(name: String, k: int, host: String, luminosity: float) -> Dictionary:
	return {
		"id": "comet_%d" % (k + 1), "name_key": "%s / %d" % [name, k + 1], "parent": host,
		"q_au": _rng.randf_range(0.3, 3.0) * sqrt(luminosity), "e": _rng.randf_range(0.6, 0.995),
		"i_deg": _rng.randf_range(0.0, 180.0), "node_deg": _rng.randf_range(0.0, 360.0),
		"arg_peri_deg": _rng.randf_range(0.0, 360.0), "perihelion_jd": Units.J2000_JD + _rng.randf_range(0.0, 36525.0),
		"radius_km": _rng.randf_range(1.0, 10.0),
	}
