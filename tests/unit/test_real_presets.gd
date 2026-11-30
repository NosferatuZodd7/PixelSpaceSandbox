extends TestCase
## The real systems beyond the Sun: each loads cleanly, its values match the
## catalogues they come from, each orbit's period fits Kepler's third law
## for the masses given, and two stars circle their shared centre with
## their planets.

const PRESETS: Array[String] = ["alpha_centauri", "trappist_1", "kepler_16", "kepler_90", "hr_8799", "sirius"]


func _load(id: String) -> StarSystem:
	var loaded: Dictionary = PresetLoader.load_file("res://data/presets/%s.json" % id)
	var errors: PackedStringArray = loaded["errors"]
	assert_true(errors.is_empty(), "%s: %s" % [id, "; ".join(errors)])
	return loaded["system"]


func _body(system: StarSystem, id: StringName) -> CelestialBody:
	var index: int = system.index_of(id)
	assert_true(index != -1, "%s is there" % id)
	return system.body(index)


func test_every_preset_loads_with_a_star_first() -> void:
	for id: String in PRESETS:
		var system: StarSystem = _load(id)
		assert_true(system.size() >= 2, "%s has bodies" % id)
		assert_true(system.body(0).is_star(), "%s starts with a star" % id)
		assert_false(system.name_key.is_empty(), "%s has a name" % id)


## Every period given in a preset agrees with the one Kepler's third law
## gives for its distance and the masses it circles (catalogue values are
## rounded and some masses estimated: within 3%).
func test_periods_fit_keplers_third_law() -> void:
	for id: String in PRESETS:
		var system: StarSystem = _load(id)
		for b: CelestialBody in system.bodies:
			var orbit: KeplerOrbit = b.orbit as KeplerOrbit
			if orbit == null:
				continue
			var parent: CelestialBody = system.body(b.parent)
			var central: float = parent.mass + b.mass
			if b.orbits_pair:
				central += system.body(parent.barycenter_partner).mass
			var expected: float = Kepler.period_years(orbit.a, central)
			assert_almost_eq(orbit.period_years() / expected, 1.0, 0.03, "%s %s: %s years, Kepler says %s" % [id, b.id, orbit.period_years(), expected])


func test_values_match_the_catalogues() -> void:
	# NASA Exoplanet Archive, composite parameters.
	var trappist: StarSystem = _load("trappist_1")
	assert_almost_eq(_body(trappist, &"trappist_1e").orbit.period_years() * Units.YEAR_DAYS, 6.101013, 1e-6, "TRAPPIST-1 e period")
	assert_almost_eq(Units.km_from_au(_body(trappist, &"trappist_1e").radius), 0.920 * Units.EARTH_RADIUS_KM, 1e-3, "TRAPPIST-1 e radius")
	assert_almost_eq(_body(trappist, &"trappist_1").mass, 0.0898, 1e-9, "TRAPPIST-1 mass")
	var kepler_90: StarSystem = _load("kepler_90")
	assert_almost_eq(Units.kg_from_solar_masses(_body(kepler_90, &"kepler_90h").mass) / Units.EARTH_MASS_KG, 203.0, 1e-6, "Kepler-90 h mass")
	assert_eq(_body(kepler_90, &"kepler_90").name_key, "BODY_KEPLER_90")
	# Wikipedia (Akeson et al. 2021; Bond et al. 2017; Sebastian et al. 2025).
	var alpha: StarSystem = _load("alpha_centauri")
	assert_almost_eq((_body(alpha, &"alpha_cen_b").orbit as KeplerOrbit).e, 0.51947, 1e-9, "Alpha Centauri A–B eccentricity")
	assert_almost_eq((_body(alpha, &"proxima_b").orbit as KeplerOrbit).a, 0.04848, 1e-9, "Proxima b distance")
	var sirius: StarSystem = _load("sirius")
	assert_almost_eq(Units.km_from_au(_body(sirius, &"sirius_b").radius) / Units.SOLAR_RADIUS_KM, 0.008098, 1e-9, "Sirius B radius")
	var kepler_16: StarSystem = _load("kepler_16")
	assert_almost_eq(_body(kepler_16, &"kepler_16b_star").mass, 0.2054, 1e-9, "Kepler-16 B mass")


## Two stars circle their shared centre, which stays put, and a planet
## around both (Kepler-16b) circles that centre, not one of the stars.
func test_a_planet_circles_both_suns() -> void:
	var system: StarSystem = _load("kepler_16")
	var a: int = system.index_of(&"kepler_16a")
	var b: int = system.index_of(&"kepler_16b_star")
	var planet: int = system.index_of(&"kepler_16b")
	var ma: float = system.body(a).mass
	var mb: float = system.body(b).mass
	for day: int in range(0, 240, 6):
		system.place_on_orbits(day / Units.YEAR_DAYS)
		var centre: Vector3 = Vector3.ZERO
		for k: int in 3:
			centre[k] = (ma * system.positions[a * 3 + k] + mb * system.positions[b * 3 + k]) / (ma + mb)
		assert_true(centre.length() < 1e-9, "day %d: the stars' centre stays put (%s)" % [day, centre])
		var p: Vector3 = Vector3(system.x(planet), system.y(planet), system.z(planet))
		assert_almost_eq(p.length(), 0.7048, 0.7048 * 0.01, "day %d: the planet circles that centre" % day)
