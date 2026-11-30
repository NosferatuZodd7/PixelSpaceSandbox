extends TestCase
## System codes: a text that makes a system again, through the player's
## changes; anything else pasted is refused, quietly.

const START: float = 26.9


func _new(spec: Dictionary, start: float) -> Simulation:
	var built: Dictionary = NewSystem.build(spec)
	var simulation: Simulation = Simulation.new(built["system"], SimClock.load_default(start))
	simulation.max_usec_per_frame = 1 << 30
	return simulation


func _run(simulation: Simulation, frames: int) -> void:
	for frame: int in frames:
		simulation.advance(1.0 / 60.0)


## A played system: a star placed, the Earth flung, the Moon removed, a law
## changed, a light pulse, a place undone; its code makes the same system
## again, to the last digit.
func test_a_code_makes_the_same_system_again() -> void:
	var spec: Dictionary = {"preset": "solar_system"}
	var played: Simulation = _new(spec, START)
	played.timeline = Timeline.new()
	played.clock.use_preset("4")
	_run(played, 20)
	var star: CelestialBody = PowerCatalog.make_body(PowerCatalog.load_file()["powers"][0], played.system)
	played.place_body(star, 4.0, 1.0, 0.0, -1.0, 2.5, 0.0, "FRONT_PLACED")
	_run(played, 15)
	var earth: int = played.system.index_of(&"earth")
	var e: int = earth * 3
	played.fling(earth, played.state.view_vel[e] * 1.1, played.state.view_vel[e + 1] * 1.1, 0.0, "FRONT_FLUNG")
	_run(played, 15)
	played.remove_body(played.system.index_of(&"moon"), "FRONT_REMOVED")
	played.set_gravity_scale(2.0)
	played.light_pulse(0)
	_run(played, 10)
	var extra: CelestialBody = PowerCatalog.make_body(PowerCatalog.load_file()["powers"][0], played.system)
	played.place_body(extra, -6.0, 2.0, 0.0, 0.0, -2.0, 0.0, "FRONT_PLACED")
	played.timeline.undo(played)
	var code: String = SystemCode.encode(spec, START, played.change_log)
	assert_true(code.begins_with("PSS1-"), "a code: %s…" % code.left(20))
	assert_true(code.length() < 4000, "short enough to paste (%d characters)" % code.length())
	var decoded: Dictionary = SystemCode.decode(code)
	assert_false(decoded.has("error"), "it reads back: %s" % decoded.get("error", ""))
	var again: Simulation = _new(decoded["spec"], decoded["start"])
	assert_eq(SystemCode.replay(again, decoded["changes"]), "", "its changes are made again")
	again.set_time(played.state.time)
	played.set_time(played.state.time)
	assert_eq(again.system.size(), played.system.size(), "the same bodies (the undone one too is gone)")
	assert_eq(again.state.g_scale, 2.0, "the same laws")
	assert_eq(again.state.pos, played.state.pos, "every body where it is, to the last digit")
	assert_eq(again.state.vel, played.state.vel, "moving the same")
	assert_eq(again.change_log.size(), played.change_log.size(), "and its own code holds the same changes")


func test_anything_else_is_refused_quietly() -> void:
	var good: String = SystemCode.encode({"preset": "solar_system"}, START, [] as Array[Dictionary])
	for text: String in ["", "hello", "PSS1-", "PSS1-@@@@", "PSS1-AAAA", good.left(good.length() - 8), good.replace("A", "B"), good + "AAAA"]:
		assert_true(SystemCode.decode(text).has("error"), "refused: %s" % text.left(30))
	assert_false(SystemCode.decode("  " + good + "\n").has("error"), "spaces around a code are fine")


## A code with impossible changes is refused at that change, not obeyed.
func test_impossible_changes_are_not_made() -> void:
	var simulation: Simulation = _new({"preset": "solar_system"}, START)
	for change: Dictionary in [
		{"op": "remove", "index": 999.0, "t": START + 0.1, "rails_tau": 0.0},
		{"op": "fling", "index": 3.0, "v": [1.0, "x", 0.0], "t": START + 0.1, "rails_tau": 0.0},
		{"op": "explode", "t": START + 0.1, "rails_tau": 0.0},
		{"op": "remove", "index": 3.0, "t": START - 10.0, "rails_tau": 0.0},
	]:
		assert_eq(SystemCode.replay(simulation, [change]), "CODE_ERROR_BROKEN", "refused: %s" % change)
	assert_true(simulation.is_present(3), "the Earth is still there")
