extends TestCase
## The random system generator: the same seed and settings always give the
## same system; requirements are met; what it makes is plausible and stable;
## limits are kept and said.

const LIMITS: Dictionary = {"stars": 4, "planets": 12, "moons": 30, "comets": 10, "bodies": 64, "particles": 4000}


func _make(settings: Dictionary) -> Dictionary:
	return SystemGenerator.generate(settings, LIMITS)


func _system(made: Dictionary) -> StarSystem:
	var loaded: Dictionary = PresetLoader.parse(made["preset"])
	var errors: PackedStringArray = loaded["errors"]
	assert_true(errors.is_empty(), "loads: %s" % "; ".join(errors))
	return loaded["system"]


func _count(system: StarSystem, kind: CelestialBody.Kind) -> int:
	var n: int = 0
	for b: CelestialBody in system.bodies:
		if b.kind == kind:
			n += 1
	return n


func test_the_same_seed_gives_the_same_system() -> void:
	var settings: Dictionary = {"seed": 1234, "stars": -1, "planets": -1}
	assert_eq(JSON.stringify(_make(settings)["preset"]), JSON.stringify(_make(settings)["preset"]), "same seed, same system")
	assert_ne(JSON.stringify(_make(settings)["preset"]), JSON.stringify(_make({"seed": 1235})["preset"]), "another seed, another system")


func test_requirements_are_met() -> void:
	for stars: int in [1, 2, 3, 4]:
		var system: StarSystem = _system(_make({"seed": 7 + stars, "stars": stars, "planets": 4, "moons": 3, "comets": 2, "inner_belt": 0, "kuiper_belt": 1, "oort_cloud": 0}))
		assert_eq(_count(system, CelestialBody.Kind.STAR), stars, "%d stars" % stars)
		assert_true(_count(system, CelestialBody.Kind.PLANET) <= 4, "at most 4 planets")
		assert_eq(system.comets.size(), 2, "2 comets")
		var kinds: PackedStringArray = []
		for belt: Dictionary in system.belts:
			kinds.append(belt["kind"])
		assert_false(kinds.has("oort"), "no Oort cloud when asked for none")
	var single: Dictionary = _make({"seed": 3, "stars": 1, "planets": 6, "moons": 5})
	var system: StarSystem = _system(single)
	assert_eq(_count(system, CelestialBody.Kind.PLANET), 6, "6 planets around one star: %s" % single["warnings"])
	var moons: int = _count(system, CelestialBody.Kind.MOON)
	assert_true(moons == 5 or (moons < 5 and single["warnings"].has("NEW_WARN_FEWER_MOONS")), "5 moons, or said why not (%d)" % moons)


func test_a_planet_in_the_habitable_zone_when_asked() -> void:
	for seed_value: int in range(20):
		var system: StarSystem = _system(_make({"seed": seed_value, "stars": 1, "habitable": true}))
		var light: float = system.body(0).luminosity
		var found: bool = false
		for b: CelestialBody in system.bodies:
			if b.kind == CelestialBody.Kind.PLANET and Astro.in_habitable_zone((b.orbit as KeplerOrbit).a, light):
				found = true
		assert_true(found, "seed %d: a planet in the habitable zone" % seed_value)


## Rocky planets inside the snow line, giants outside; neighbours ten mutual
## Hill radii apart; a star far from a close pair, ten times as far out.
func test_what_it_makes_is_plausible() -> void:
	for seed_value: int in range(60):
		var system: StarSystem = _system(_make({"seed": seed_value}))
		var star: CelestialBody = system.body(0)
		var light: float = star.luminosity
		var central: float = star.mass
		if star.barycenter_partner != -1 and (system.body(star.barycenter_partner).orbit as KeplerOrbit).a < 1.0:
			light += system.body(star.barycenter_partner).luminosity
			central += system.body(star.barycenter_partner).mass
		var snow_line: float = 2.7 * sqrt(light)
		var planets: Array[CelestialBody] = []
		for b: CelestialBody in system.bodies:
			if b.kind == CelestialBody.Kind.PLANET:
				planets.append(b)
				var mass_earths: float = b.mass * Units.SOLAR_MASS_KG / Units.EARTH_MASS_KG
				var a: float = (b.orbit as KeplerOrbit).a
				assert_true(mass_earths < 8.0 or a > snow_line * 0.99, "seed %d: a giant of %.0f Earths at %.2f AU, snow line %.2f" % [seed_value, mass_earths, a, snow_line])
		for k: int in range(1, planets.size()):
			var a1: float = (planets[k - 1].orbit as KeplerOrbit).a
			var a2: float = (planets[k].orbit as KeplerOrbit).a
			var hill: float = pow((planets[k - 1].mass + planets[k].mass) / (3.0 * central), 1.0 / 3.0) * (a1 + a2) * 0.5
			assert_true((a2 - a1) / hill >= 9.99, "seed %d: planets %.1f mutual Hill radii apart" % [seed_value, (a2 - a1) / hill])
		if system.size() > 2 and system.body(2).is_star():
			var inner: float = (system.body(1).orbit as KeplerOrbit).a
			var outer: float = (system.body(2).orbit as KeplerOrbit).a
			assert_true(outer >= 10.0 * inner, "seed %d: hierarchical stars (%.2f and %.0f AU)" % [seed_value, inner, outer])


func test_limits_are_kept_and_said() -> void:
	var made: Dictionary = _make({"seed": 5, "stars": 9, "planets": 50, "moons": 200, "comets": 99})
	var system: StarSystem = _system(made)
	assert_eq(_count(system, CelestialBody.Kind.STAR), 4, "4 stars at most")
	assert_true(_count(system, CelestialBody.Kind.PLANET) <= 12, "12 planets at most")
	assert_true(system.size() <= 64, "64 bodies at most")
	assert_eq(system.comets.size(), 10, "10 comets at most")
	assert_true((made["warnings"] as PackedStringArray).has("NEW_WARN_LIMIT"), "and the player is told")
	assert_true(float(made["cost"]) <= 1.0, "within the budget")


## Star types are drawn like real ones: most are red dwarfs.
func test_star_types_are_weighted_like_real_ones() -> void:
	var red: int = 0
	for seed_value: int in 300:
		var made: Dictionary = _make({"seed": seed_value, "stars": 1, "planets": 0})
		if float(made["preset"]["bodies"][0]["mass_kg"]) / Units.SOLAR_MASS_KG < 0.45:
			red += 1
	assert_almost_eq(red / 300.0, 0.70, 0.08, "red dwarfs: %d of 300" % red)


## A few random systems, integrated for twenty years, keep their planets.
func test_random_systems_hold_together() -> void:
	for seed_value: int in [11, 22, 33]:
		var system: StarSystem = _system(_make({"seed": seed_value, "planets": 5, "moons": 0, "oort_cloud": 0, "kuiper_belt": 0, "inner_belt": 0, "comets": 0}))
		var simulation: Simulation = Simulation.new(system, SimClock.load_default(26.9))
		simulation.max_usec_per_frame = 1 << 30
		simulation.max_steps_per_frame = 1 << 30
		simulation.leave_pristine()
		simulation.set_time(simulation.clock.time + 20.0)
		for i: int in system.size():
			assert_true(simulation.is_present(i), "seed %d: %s still there" % [seed_value, system.body(i).name_key])
		var merges: Array[Dictionary] = simulation.events.filter(func(e: Dictionary) -> bool: return e["kind"] != "impact")
		assert_true(merges.is_empty(), "seed %d: nothing collided: %s" % [seed_value, merges])
