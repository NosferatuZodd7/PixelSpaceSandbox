extends TestCase
## Stars age in the game (data/stellar_tracks.json): the Sun brightens on
## the main sequence, swells into a red giant that swallows Mercury while
## the planets it keeps drift outward as it loses mass, and
## ends as a white dwarf; each change is news that travels at c; the world
## law can stop it.

const START: float = 26.8
const GYR: float = 1e9


func _solar_system() -> Simulation:
	var built: Dictionary = NewSystem.build({"preset": "solar_system"})
	return Simulation.new(built["system"], SimClock.load_default(START))


func _sun(simulation: Simulation) -> int:
	return simulation.system.index_of(&"sun")


func test_the_sun_brightens_on_the_main_sequence() -> void:
	var simulation: Simulation = _solar_system()
	var sun: int = _sun(simulation)
	simulation.set_time(START + 1.0 * GYR)
	var expected: float = StellarEvolution.at(1.0, 5.57 * GYR)["luminosity"]
	assert_almost_eq(simulation.system.body(sun).luminosity, expected, 0.06 * expected, "a billion years on, 10% brighter")
	assert_true(simulation.is_pristine(), "with its mass unchanged, the planets still follow their orbits")
	assert_eq(simulation.system.body(sun).mass, 1.0, "the same mass")
	var felt: float = simulation.felt_luminosity(sun, 1.0, 0.0, 0.0)
	assert_almost_eq(felt, simulation.system.body(sun).luminosity, 1e-9, "its light has reached the Earth's orbit")
	var zone: float = Astro.habitable_zone_inner(felt)
	assert_true(zone > Astro.habitable_zone_inner(1.0) * 1.03, "and the habitable zone moved out (%s AU)" % zone)


func test_the_sun_becomes_a_red_giant_then_a_white_dwarf() -> void:
	var simulation: Simulation = _solar_system()
	var sun: int = _sun(simulation)
	var earth: int = simulation.system.index_of(&"earth")
	var jupiter: int = simulation.system.index_of(&"jupiter")
	simulation.clock.speed_index = Array(simulation.clock.ladder).find(31557600000000000.0)
	simulation.clock.paused = false
	var phases: Array[StringName] = []
	var frames: int = 0
	while simulation.clock.time < START + 7.9 * GYR and frames < 2000:
		simulation.advance(1.0 / 60.0)
		frames += 1
		for event: Dictionary in simulation.events:
			if event["kind"] == "phase":
				phases.append(event["phase"])
		simulation.events.clear()
	for phase: StringName in [&"subgiant", &"red_giant", &"horizontal_branch", &"asymptotic_giant", &"white_dwarf"]:
		assert_true(phases.has(phase), "the Sun went through %s (%s)" % [phase, phases])
	var body: CelestialBody = simulation.system.body(sun)
	assert_true(body.mass > 0.5 and body.mass < 0.6, "a white dwarf of about half a solar mass (%s)" % body.mass)
	assert_true(body.radius * Units.AU_KM < 15000.0, "the size of the Earth")
	assert_false(simulation.is_present(simulation.system.index_of(&"mercury")), "Mercury was swallowed")
	# Venus drifts out as fast as the star swells (no tides pull it in here).
	assert_true(simulation.is_present(earth), "the Earth was not")
	var at: PackedFloat64Array = simulation.state.view_pos
	var earth_distance: float = Vector3(at[earth * 3] - at[sun * 3], at[earth * 3 + 1] - at[sun * 3 + 1], at[earth * 3 + 2] - at[sun * 3 + 2]).length()
	var jupiter_distance: float = Vector3(at[jupiter * 3] - at[sun * 3], at[jupiter * 3 + 1] - at[sun * 3 + 1], at[jupiter * 3 + 2] - at[sun * 3 + 2]).length()
	assert_true(earth_distance > 1.5 and earth_distance < 2.3, "the Earth drifted out as the Sun lost mass (%s AU)" % earth_distance)
	assert_true(jupiter_distance > 8.0 and jupiter_distance < 12.0, "Jupiter too (%s AU)" % jupiter_distance)


func test_each_change_of_a_star_is_news_at_the_speed_of_light() -> void:
	var simulation: Simulation = _solar_system()
	var fronts: int = simulation.fronts.size()
	simulation.set_time(START + 1.0 * GYR)
	assert_true(simulation.fronts.size() > fronts or simulation.state.light_base[_sun(simulation)] != 1.0, "a light front left the Sun")


func test_ageing_can_be_stopped() -> void:
	var simulation: Simulation = _solar_system()
	simulation.set_ageing(false)
	simulation.set_time(START + 1.0 * GYR)
	assert_eq(simulation.system.body(_sun(simulation)).luminosity, 1.0, "the Sun stays as it is")
	assert_false(simulation.ageing, "the law is off")
