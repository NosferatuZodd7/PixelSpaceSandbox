extends TestCase
## The "what if?" scenarios: each is a real system with changes made at the
## start, and each change spreads at the speed of light like the player's.

const START: float = 26.9


func _start(id: String) -> Simulation:
	var built: Dictionary = NewSystem.build({"scenario": id})
	var errors: PackedStringArray = built["errors"]
	assert_true(errors.is_empty(), "%s: %s" % [id, "; ".join(errors)])
	var simulation: Simulation = Simulation.new(built["system"], SimClock.load_default(START))
	simulation.max_usec_per_frame = 1 << 30
	errors = NewSystem.apply_changes(simulation, built["changes"])
	assert_true(errors.is_empty(), "%s changes: %s" % [id, "; ".join(errors)])
	return simulation


func _index(simulation: Simulation, id: StringName) -> int:
	return simulation.system.index_of(id)


func test_every_scenario_starts_cleanly() -> void:
	for id: String in NewSystem.scenario_ids():
		var simulation: Simulation = _start(id)
		simulation.advance(1.0 / 60.0)
		assert_false(simulation.state.pristine, "%s: the system has been changed" % id)


func test_a_second_sun() -> void:
	var simulation: Simulation = _start("second_sun")
	var stars: int = 0
	for i: int in simulation.system.size():
		if simulation.system.body(i).is_star() and simulation.is_present(i):
			stars += 1
	assert_eq(stars, 2, "two suns")


func test_jupiter_turned_into_a_star() -> void:
	var simulation: Simulation = _start("jupiter_star")
	var jupiter: int = _index(simulation, &"jupiter")
	assert_true(simulation.system.body(jupiter).is_star(), "Jupiter is a star")
	assert_almost_eq(simulation.state.final_mass(jupiter), 0.08, 1e-9, "as heavy as the lightest stars")
	assert_true(simulation.state.final_light(jupiter) > 0.0, "and it shines")
	assert_eq(simulation.system.body(jupiter).name_key, "BODY_JUPITER", "still called Jupiter")


func test_earth_without_the_moon() -> void:
	var simulation: Simulation = _start("earth_without_moon")
	assert_false(simulation.is_present(_index(simulation, &"moon")), "the Moon is gone")


## The Sun vanishes, but the Earth goes on circling where it was and is lit
## for 8 minutes 19 seconds, until the news arrives.
func test_the_sun_vanishing() -> void:
	var simulation: Simulation = _start("sun_vanishes")
	var earth: int = _index(simulation, &"earth")
	var e: int = earth * 3
	simulation.clock.use_preset("1")
	simulation.advance(1.0 / 60.0)
	var x: float = simulation.state.view_pos[e]
	var y: float = simulation.state.view_pos[e + 1]
	assert_true(simulation.felt_luminosity(0, x, y, 0.0) > 0.9, "still lit just after")
	simulation.set_time(simulation.clock.time + 8.0 / (60.0 * 24.0 * Units.YEAR_DAYS))
	x = simulation.state.view_pos[e]
	y = simulation.state.view_pos[e + 1]
	assert_true(simulation.felt_luminosity(0, x, y, 0.0) > 0.9, "and 8 minutes later")
	simulation.set_time(simulation.clock.time + 1.0 / (60.0 * 24.0 * Units.YEAR_DAYS))
	x = simulation.state.view_pos[e]
	y = simulation.state.view_pos[e + 1]
	assert_eq(simulation.felt_luminosity(0, x, y, 0.0), 0.0, "dark after 8 min 19 s")


## The Sun as a red giant reaches past Venus's orbit: Mercury and Venus are
## swallowed.
func test_the_sun_as_a_red_giant() -> void:
	var simulation: Simulation = _start("sun_red_giant")
	assert_true(Units.km_from_au(simulation.state.radius[0]) > 0.75 * Units.AU_KM, "the Sun reaches past Venus")
	simulation.clock.use_preset("4")
	for frame: int in 30:
		simulation.advance(1.0 / 60.0)
	assert_false(simulation.is_present(_index(simulation, &"mercury")), "Mercury swallowed")
	assert_false(simulation.is_present(_index(simulation, &"venus")), "Venus swallowed")
	assert_true(simulation.is_present(_index(simulation, &"earth")), "the Earth is not")


## Rogue bodies start far out, heading in.
func test_rogue_bodies_head_into_the_system() -> void:
	for id: String in ["rogue_black_hole", "rogue_planet_belt"]:
		var simulation: Simulation = _start(id)
		var rogue: int = simulation.system.size() - 1
		var b: int = rogue * 3
		var position: Vector2 = Vector2(simulation.state.pos[b], simulation.state.pos[b + 1])
		var velocity: Vector2 = Vector2(simulation.state.vel[b] - simulation.state.vel[0], simulation.state.vel[b + 1] - simulation.state.vel[1])
		assert_true(position.length() > 5.0, "%s starts far out" % id)
		assert_true(velocity.dot(-position) > 0.0, "%s heads in" % id)
